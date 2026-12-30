/************************************************************************
 * @description A library of useful After Effects functions to speed up common tasks
 * Functions are not guaranteed to work correctly on previous versions of AE. Please see the version number below to know which version of AE I am currently using for testing.
 * @aeVer 27.0.1
 * @author tomshi
 * @date 2026/12/30
 * @version 1.8.3
 ***********************************************************************/

; { \\ #Includes
#Include "%A_Appdata%\tomshi\lib"
#Include KSA\Keyboard Shortcut Adjustments.ahk
#Include Classes\Settings.ahk
#Include Classes\block.ahk
#Include Classes\coord.ahk
#Include Classes\ptf.ahk
#Include Classes\tool.ahk
#Include Classes\keys.ahk
#Include Classes\obj.ahk
#Include Classes\cmd.ahk
#Include Classes\winGet.ahk
#Include Classes\errorLog.ahk
#Include Classes\switchTo.ahk
#Include Classes\clip.ahk
#Include Classes\null.ahk
#Include Classes\Apps\docker.ahk
#Include Classes\Editors\AdobeRemoteUXP.ahk
#Include Classes\Editors\AdobeDict.ahk
#Include Other\UIA\UIA.ahk
#Include Other\_socket.ahk
#Include Other\WinEvent.ahk
#Include Other\ShinsImageScanClass.ahk
#Include Functions\delaySI.ahk
#Include Functions\detect.ahk
#Include Functions\determineAdobeVer.ahk
#Include Functions\isObjHasProp.ahk
; }

;Although I have some scripts for AE, they aren't as kept up to date as their Premiere cousins - most of my work is in premiere and the work that I do within AE is usually the same from project to project so there isn't as much room for expansion/experimentation. After Effects is also a lot harder to script for as it is significantly more sluggish and is more difficult to tell when you're within certain parts of the program making it harder for ahk to know when it's supposed to move on outside of just coding in multiple seconds worth of sleeps until AE chooses to react. As a result of all of this, some of these scripts may, at anytime, stop functioning the way I originally coded them to as AE decides to be ever so slightly more sluggish than previously and breaks everything - this has generally caused me to not only shy away from creating scripts for AE, but has also caused me to stop using some of the ones I create as they tend to break far too often which at the end of the day just wastes more of my time than is worth it

class AE extends AdobeRemoteUXP {

    static __New() {
        if A_ScriptName = "Multi Download"
            return
        try this.UserSettings := CLSID_Objs.load("UserSettings")
        catch {
            this.UserSettings := UserPref(true)
        }
        this.currentSetVer := SubStr(this.UserSettings.aeVer, 2)

        for name in AE.OwnProps() {
            ;// skip anything private (convention: starts with `__`), and __New itself
            if (SubStr(name, 1, 2) = "__")
                continue
            desc := AE.GetOwnPropDesc(name)
            if !desc.HasOwnProp("Call")
                continue
            orig := desc.Call
            AE.DefineProp(name, {Call: __guarded.Bind(orig)})
        }

        __guarded(orig, self, args*) {
            AE.__ensureChecked()
            return orig(self, args*)
        }

        this.__setCommonDict()
        if A_ScriptName != "Core Functionality.ahk" && winExt.ExistRegex("Core Functionality.ahk",,,, true) && !this.__ignoreWinExist() {
            try {
                activeObj := CLSID_Objs.load("ae")
                ignoreProps := Map('__checkedInstall', true, "ignoreWins", true, "KSA", true, "defaultTheme", true, "prevSeqDelay", true, "useSwapSequences", true, "toggleableButtons", true)
                for propName, propVal in activeObj.OwnProps() {
                    if this.HasProp(propName) && !ignoreProps.Has(propName) {
                        try this.%propName% := propVal
                    }
                }
                activeObj := ""
            }
        }

        node    := this.__isNodeInstalled()
        cepInst := this.__isRemoteInstalled()
        uxpInst := this.__isUXPInstalled()
        if A_ScriptName = "Core Functionality.ahk" && node != false && cepInst != false {
            if !this.regInst
                this.regInst := this.__isRegInstalledVer()
            if this.regInst = false
                goto notCore
            ;// check for aeremote and NPM before setting timer
            extensionsPath := A_AppData "\Adobe\CEP\extensions"
            remotePath     := extensionsPath "\AERemote"
            getNPM := cmd.result('powershell -c "Get-Command -Name npm -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Source -First 1"')
            if DirExist(remotePath) && (getNPM != false && getNPM != "") {
                SetTimer(this.__checkRemote.Bind(this, this.portCEP, "cep"), 2000)
                ; SetTimer(this.__checkRemote.Bind(this, this.portUXP, "uxp"), 2000)
            }
        }
        notCore:
        if A_ScriptName = "Core Functionality.ahk" && node != false && uxpInst != false {
            if this.regInst != "" && this.regInst != false
                SetTimer(this.__checkRemote.Bind(this, this.portUXP, "uxp"), 2000)
        }
    }

    static regInst := ""
    static __checkedInstall := false
    static __localeWarn     := false
    static ignoreWins := ["- Tomshi Installer", "Install Tomshi AHK", "uninstall.ahk", "closeAll.ahk", "reloadAll.ahk"]

    ;// whole timeline coords
    static timelineVals := false
    static w_timelineX  := false
    static w_timelineY  := false
    static w_timelineX2 := false
    static w_timelineY2 := false
    ;// panel timeline coords
    static p_timelineX  := false
    static p_timelineY  := false
    static p_timelineX2 := false
    static p_timelineY2 := false

    static _scan := ""
    static _scanTitle := ""

    ;// ====== `AdobeRemoteUXP` configuration ======
    static __app        := "ae"
    static __appName    := "After Effects"
    static __remoteName := "AERemote"
    static __uxpPrefix  := "ae/"
    static __notConnStr := "After Effects is not connected"

    ;// AERemote UXP variables
    static portUXP         := 42401
    static remoteActiveUXP := "loading"
    static remoteDirUXP    := A_AppData "\Adobe\UXP\Plugins\External\PremiereRemote-uxp\client"
    static indexFileUXP    := this.remoteDirUXP "\src\generated\registry.ts"

    static __uxpInstalled  := null
    static __uxpFuncMap    := false
    static __uxpRegStamp   := ""
    static __uxpOpen       := false

    ;// ====== `AdobeRemoteUXP` hooks ======
    static __getWinObj() => WinGet.AEName()
    static __checkUXPFunc(checkFunc) => this.__checkAERemoteFunc(checkFunc, "uxp")
    ; static __uxpExtraCheck() => !!getExtensionVersion("AERemote")

    /**
     * Checks class values to determine if timeline values need to be set. Will also check the `ae` object shared by `Core Functionality.ahk`
     * @returns {Boolean}
     */
    static __checkTimelineValues() {
        timelineValsArr := ["timelineVals", "w_timelineX", "w_timelineY", "w_timelineX2", "w_timelineY2", "p_timelineX", "p_timelineY", "p_timelineX2", "p_timelineY2"]
        try ae_timelineVals := CLSID_Objs.loadProp("ae", timelineValsArr)
        catch {
            errorLog(MethodError("Checking timeline values failed to connect to After Effects comobj"))
            return false
        }
        if (this.timelineVals = false || ae_timelineVals["timelineVals"] = false)
            return false
        try {
            for i, v in timelineValsArr {
                if v = "timelineVals"
                    continue
                if this.%v% != ae_timelineVals[v]
                    this.%v% := ae_timelineVals[v]
            }
        } catch as e {
            errorLog(e)
            return false
        }
        return true
    }

    /**
     * Checks to see if the timeline values within `ae {` have been set. If not, this function will attempt to retrieve them.
     * @param {Boolean} tools whether you wish to have tooltips appear informing the user about timeline values
     * @returns {Boolean}
     */
    static __setTimelineValues(tools := true) {
        if !this.__checkTimelineValues() {
            if !this.getTimeline(tools)
                return false
        }
        return true
    }

    /**
     * Determines the timeline coordinates. Will pull values from the `ae` object shared by `Core Functionality.ahk` if they have already been set.
     * @returns {Boolean}
     */
    static getTimeline(tools := true) {
        if this.__checkTimelineValues() != false
            return true
        Critical()
        if A_ScriptName != "Core Functionality.ahk" {
            try {
                vars := ["w_timelineX", "w_timelineY", "w_timelineX2", "w_timelineY2", "p_timelineX", "p_timelineY", "p_timelineX2", "p_timelineY2", "timelineVals"]
                ae_vals := CLSID_Objs.loadProp("ae", vars)
                if ae_vals["timelineVals"] = true {
                    coord.s()
                    for v in vars {
                        this.%v% := ae_vals[v]
                    }
                    this.timelineVals := true
                    return true
                }
            } catch {
                Critical("Off")
                notifyExt.showIfNotExist("failedCSLIDobj",, "1_Failed to interact with ComObj, it may not be initialised yet.`nTry again soon.",,,, 'POS=BR BC=C72424 show=Fade@250 hide=Fade@250')
                keys.allWait()
                return false
            }
        }

        getTitle := WinGet.AEName()
        if !getTitle || !isObjHasProp(getTitle, "winTitle", false) {
            errorLog(UnsetError("Could not determine AE window title", -1))
            Critical("Off")
            keys.allWait()
            return false
        }
        if !InStr(getTitle.winTitle, "Adobe After Effects 20" ptf.AEYearVer " -") && !InStr(getTitle.winTitle, "Adobe After Effects (Beta)") {
            Critical("Off")
            keys.allWait()
            return false
        }
        if !this.setShinsIMG() {
            Critical("Off")
            keys.allWait()
            return false
        }
        coord.s()
        try {
            aeWin := uia.ElementFromHandle(getTitle.winTitle,, false)
            timelinePanel := aeWin.FindElement({Type: 50033, Name: "AE Timeline"})
            searchBars := timelinePanel.FindElements({Type: 50014, Name: "UI_ScrollBar"})
            wholePanel := {x1: timelinePanel.location.x, x2: timelinePanel.location.x+timelinePanel.location.w, y1: timelinePanel.location.y, y2: timelinePanel.location.y+timelinePanel.location.h}
            ; scroll1 := {x1: searchBars[1].location.x, x2: searchBars[1].location.x+searchBars[1].location.w, y1: searchBars[1].location.y, y2: searchBars[1].location.y+searchBars[1].location.h}
            scroll2 := {x1: searchBars[2].location.x, x2: searchBars[2].location.x+searchBars[2].location.w, y1: searchBars[2].location.y, y2: searchBars[2].location.y+searchBars[2].location.h}
        } catch {
            Critical("Off")
            keys.allWait()
            return false
        }


        if (!this._scan.Image(ptf.AE "graph.png",, &x, &y) && !this._scan.Image(ptf.AE "graph2.png",, &x, &y)) || !this._scan.Image(ptf.AE "marker.png",, &endX, &endY) {
            Critical("Off")
            keys.allWait()
            return false
        }
        coord.clientToScreen(x, y, this._scan.hwnd, this._scan.WindowScale, &x, &y)
        coord.clientToScreen(endX, endY, this._scan.hwnd, this._scan.WindowScale, &endX, &endY)

        if A_ScriptName != "Core Functionality.ahk" {
            try {
                activeObj := CLSID_Objs.load("ae")
                coord.s()
                activeObj.w_timelineX  := this.w_timelineX := wholePanel.x1
                activeObj.w_timelineY  := this.w_timelineY := wholePanel.y1
                activeObj.w_timelineX2 := this.w_timelineX2 := wholePanel.x2
                activeObj.w_timelineY2 := this.w_timelineY2 := wholePanel.y2
                activeObj.p_timelineX  := this.p_timelineX  := x + 30
                activeObj.p_timelineY  := this.p_timelineY  := y + 8
                activeObj.p_timelineX2 := this.p_timelineX2 := endX - 12
                activeObj.p_timelineY2 := this.p_timelineY2 := scroll2.y1+7
                activeObj.timelineVals := this.timelineVals := true
                activeObj := ""
            } catch {
                notifyExt.showIfNotExist("failedCSLIDobj",, "2_Failed to interact with ComObj, it may not be initialised yet.`nTry again soon.",,,, 'POS=BR BC=C72424 show=Fade@250 hide=Fade@250')
                Critical("Off")
                keys.allWait()
                return false
            }
        }

        if tools = true {
            notifyExt.showIfNotExist("aeTimelineCoords",, "Timeline Coordinates successfully determined.", 'C:\Windows\System32\imageres.dll|icon61',,, 'POS=BR DUR=3 MALI=CENTER BC=0x1F1F1F bdr=0x5959FF show=Fade@250 hide=Fade@250')
        }
        Critical("Off")
        return true
    }

    static __ignoreWinExist(ignoreWins := this.ignoreWins) {
        Critical()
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

        if (!this.__isNodeInstalled() || !this.__isRemoteInstalled()) && !this.__ignoreWinExist() {
            throwStr := (!this.__isNodeInstalled() && !this.__isRemoteInstalled()) ? "Node.js & AERemote are not Installed. Both are  required.`nPlease reinstall for proper functionality." : ((!this.__isNodeInstalled() && this.__isRemoteInstalled()) ? "Node.js is not currently installed. It is required for proper functionality.`nPlease install Node.js and try again." : "AERemote is not currently installed. It is required for proper functionality.`nPlease install AERemote and try again.")
            if A_ScriptName != "Core Functionality.ahk" && !this.__ignoreWinExist()
                throw TargetError(throwStr, -1)
            else
                errorLog(TargetError(throwStr, -1))
        }

        ;// ensure minimum version
        if !this.regInst
            this.regInst := this.__isRegInstalledVer()
        switch this.regInst {
            case false:
                (A_ScriptName != "Core Functionality.ahk" && !this.__ignoreWinExist()) ? errorLog(TargetError("After Effects is not currently installed or the incorrect version is set.", -1),,, true) : errorLog(TargetError("After Effects is not currently installed or the incorrect version is set.", -1))
            default:
                if VerCompare(this.regInst.version, this.minVer) < 0 {
                    (A_ScriptName != "Core Functionality.ahk" && !this.__ignoreWinExist()) ? errorLog(TargetError("Installed version of After Effects is not supported.`nMin version: " this.minVer, -1, this.regInst.version),,, true) : errorLog(TargetError("Installed version of After Effects is not supported.`nMin version: " this.minVer, -1, this.regInst.version))
                }
        }

        if A_ScriptName != "Core Functionality.ahk" && winExt.ExistRegex("Core Functionality.ahk",,,, true) {
            try this.__localeWarn := CLSID_Objs.loadProp("ae", "__localeWarn")
        }
        if this.regInst != false && !this.__localeWarn {
            locale := this.__getAELocale()
            if locale != "en_US" || !InStr(locale, "en_US") {
                if A_ScriptName != "Core Functionality.ahk"
                    CLSID_Objs.writeProp("ae", "__localeWarn", true)
                else
                    this.__localeWarn := true
                notifyExt.showIfNotExist('localeNotUS', '⚠️ Locale Mismatch ⚠️', 'This repo uses hard coded UIA values that are generally expected to be in US English. If your system is in another Locale, these UIA values may be different and you may encounter issues.',,,, 'pos=CT dur=10 tali=Center mali=Center bc=0x6A0000 bdr=Red show=Fade@250 hide=Fade@250 maxW=400')
            }
        }
    }

    /**
     * returns the locale of the currently installed version of premiere
     * @returns {String}
     */
    static __getAELocale() {
        try {
            p := loadXML(FileRead(ptf.ProgFi "\Adobe\Adobe After Effects " SubStr(A_YYYY, 1, 2) SubStr(this.currentSetVer, 1, 2) "\Support Files\AMT\application.xml"))
            node := p.selectSingleNode('/Configuration/Payload/Data[@key="installedLanguages"]')
            return node.text
        }
        return ""
    }

    /**
     * Sets values for common strings that are required to be localised
     */
    static __setCommonDict() {
        vars := {
            ;// Windows
            windowLocale_SaveProj:       {location: "$$$/AE/Egg/Dialog/Progress/SaveProject/Title",  file: "after_effects_{locale}.dat", default: "Save Project"},
            windowLocale_SaveAs:         {location: "$$$/AE/File/SaveAs/NamePrompt",                 file: "after_effects_{locale}.dat", default: "Save As"},
            windowLocale_ImportFile:     {location: "$$$/AE/ImportDialog/ImportSingle",              file: "after_effects_{locale}.dat", default: "Import File"},
            windowLocale_ImportMulti:    {location: "$$$/AE/ImportDialog/ImportMultiple",            file: "after_effects_{locale}.dat", default: "Import Multiple Files"},
            windowLocale_ImportPrem:     {location: "$$$/AE/PremiereProImport/ImportProjectTitle",   file: "after_effects_{locale}.dat", default: "Import Adobe Premiere Project"},
            windowLocale_ImportVanish:   {location: "$$$/ae/ImportVanishingPoint/DialogPrompt",      file: "after_effects_{locale}.dat", default: "Select A Vanishing Point Exchange (.vpe) to Import"},
            windowLocale_NewPlaceholder: {location: "$$$/AE/dialogs/NewPlaceholder/dialog",          file: "after_effects_{locale}.dat", default: "New Placeholder"},
            windowLocale_SolidSettings:  {location: "$$$/AE/Dialogs/Solid/dialog",                   file: "after_effects_{locale}.dat", default: "Solid Settings"},
            windowLocale_CompSettings:   {location: "$$$/AE/Dialogs/CompSettings/dialog",            file: "after_effects_{locale}.dat", default: "Composition Settings"},
            windowLocale_KbdShortcuts:   {location: "$$$/dvaeve/ksv/kResDLGShortcutsDlgTitle",       file: "after_effects_{locale}.dat", default: "Keyboard Shortcuts"},
            windowLocale_Prefs:          {location: "$$$/AE/Dialog/PrefsDialog",                     file: "after_effects_{locale}.dat", default: "Preferences"},
            windowLocale_Open:           {location: "$$$/AE/MenuID/0239/Open_4046",                  file: "after_effects_{locale}.dat", default: "Open"},
            windowLocale_OpenProj:       {location: "$$$/AE/Egg/Dialog/Progress/ProjectLoad/Title",  file: "after_effects_{locale}.dat", default: "Open Project"},
            windowLocale_ObjMatte:       {location: "$$$/AE/Coachmark/RotobrushTool/Title",          file: "after_effects_{locale}.dat", default: "Object Matte"},

            ;// buttons
            buttLocale_Fit:              {location: "$$$/AE/ItemButtonBar/MagnificationPopup/Fit",        file: "after_effects_{locale}.dat", default: "Fit"},
            buttLocale_FitUpTo100:       {location: "$$$/AE/ItemButtonBar/MagnificationPopup/FitUpTo100", file: "after_effects_{locale}.dat", default: "Fit up to 100%"}
        }

        ;// reuse the values Core Functionality already resolved, otherwise look them up here
        fromCore := ""
        if A_ScriptName != "Core Functionality.ahk" && winExt.ExistRegex("Core Functionality.ahk",,,, true) {
            names := []
            for name in vars.OwnProps()
                names.Push(name)
            try fromCore := CLSID_Objs.loadProp("ae", names)
        }

        for name, v in vars.OwnProps() {
            val := ""
            if IsObject(fromCore)
                try val := fromCore[name]
            this.%name% := (val != "") ? val : aeDict.loc(v.location, v.file, v.default, v.HasOwnProp("stripAccel") && v.stripAccel)
        }
    }
    static aeDict_Locale := ""

    ;// CEP + UXP socket probe. (UXP only needs `AdobeRemoteUXP.__checkRemoteUXP()` but this is kept as it also serves CEP)
    static __checkRemote(port := 42500, cepOrUXP := "cep") {
        if !WinExist(this.winTitle)
            return
        try {
            sock := winsock("probe", (s,e,c) => this.__probeCB(s,e,c, cepOrUXP), "IPV4")
            sock.Connect("localhost", port)
        } catch {
            errorLog(TargetError("Couldn't probe localhost", -1))
            return
        }
    }

    ;// overrides the (UXP only) `__probeCB()` in `AdobeRemoteUXP` as AE also needs to handle CEP
    static __probeCB(sock, event, err, cepOrUXP) {
        if (event = "Connect") {
            (cepOrUXP = "cep") ? this.remoteActiveCEP := (err = 0) : this.remoteActiveUXP := (err = 0)
            sock.Close()
        } else if (event = "Close") {
            (cepOrUXP = "cep") ? this.remoteActiveCEP := false : this.remoteActiveUXP := false
            sock.Close()
        }
    }
    static __isNodeInstalled() => RegRead("HKLM\SOFTWARE\Node.js", "Version", 0)
    static __isRemoteInstalled() {
        if this.__cepInstalled = false || this.__cepInstalled = true
            return this.__cepInstalled
        if (DirExist(this.remoteDirCEP) && FileExist(this.indexFileCEP)) {
            this.__cepInstalled := true
            return true
        }
        this.__cepInstalled := false
        return false
    }
    static __isRegInstalledVer() => determineAdobeVer({baseName: "AfterFX.exe", beta: "AfterFX (Beta).exe"})

    static UserSettings := ""
    static currentSetVer := ""
    static minVer := "22.6"
    static spectrumUI_Version := "25.0"

    static exeTitle := Editors.AE.winTitle
    static winTitle := this.exeTitle
    static class := Editors.AE.class
    static path := ptf["AE"]

    static portCEP := 42500
    static remoteDirCEP := A_AppData "\Adobe\CEP\extensions\AERemote"
    static indexFileCEP := this.remoteDirCEP "\host\src\index.tsx"

    static focusColour {
        get {
            switch {
                case VerCompare(this.currentSetVer, this.spectrumUI_Version) >= 0: return 0x066CE7
                case VerCompare(this.currentSetVer, this.spectrumUI_Version) < 0:  return 0x2D8CEB
            }
        }
    }
    static currentYearVer {
        get =>  SubStr(this.UserSettings.aeVer, 2, 2)
    }

    static __cepInstalled := null
    static __cepFuncMap   := false
    static __cepOpen      := false

    /**
     * This function is syntatic sugar to activate an After Effects UXP function through the PremiereRemote server. If the function returns a `json` object, this function will attempt to pass that back as such. The actual logic lives in `AdobeRemoteUXP.__remoteUXPCore()`
     *
     * ## Warning
     * ##### *If you intend on sending a parameter that contains a SPACE you need to use `%20` instead. ie; instead of `Gaussian Blur`, use `Gaussian%20Blur`*. The function will attempt to rectify this for you automatically, but relying on such could result in issues.
     * ##### Similarly; sending a parameter with `&` may cause issues. It is recommended to send `%26` instead.
     * @param {String} whichFunc the function you wish to call, including the file name; eg. `custom/save`. The `ae/` prefix is optional and added for you.
     * @param {Boolean} [runAsync=false] determines whether to tell `cmd.httpGet()` to run synchronously or asynchronously
     * @param {Varadic/String} params any additional paramaters, as `name=value` strings. do **not** add the `&` between paramaters, this function will add that itself
     * @returns {String | Boolean | Object | null}
     * ```
     * ae.__remoteUXP("custom/save")
     * ae.__remoteUXP("custom/setPlayheadSeconds",, "seconds=5")
     * ae.__remoteUXP("custom/applyEffectOnAllSelectedLayers",, "effectName=Gaussian%20Blur")
     * ```
     */
    static __remoteUXP(whichFunc, runAsync := false, params*) => this.__remoteUXPCore(whichFunc, runAsync, params*)

    /**
     * This function is syntatic sugar to activate a [AERemote](https://github.com/Tomshiii/PremiereRemote/tree/AE) function
     * @param {String} whichFunc the function you wish to call
     * @param {Boolean} [runAsync=false] determines whether tell `cmd.httpGet()` to run synchronously or asynchronously
     * @param {Varadic/String} params any additional paramaters you need to pass to your function. do **not** add the `&` that goes between paramaters, this function will add that itself
     *
     * ## Warning
     *
     * ##### *If you intend on sending a parameter that contains a SPACE you need to use `%20` instead. ie; instead of `Gaussian Blur`, use `Gaussian%20Blur`*. The function will attempt to rectify this for you automatically, but relying on such could result in issues.
     * ##### Similarly; sending a parameter with `&` may cause issues. It is recommended to send `%26` instead. This function will attempt to rectify the issue itself but again, relying on such could result in issues.
     * @returns {String | Boolean | null}
     */
    static __remoteCEP(whichFunc, runAsync := false, params*) {
        if !this.__checkAERemoteDir(whichFunc) {
            errorLog(TargetError("AERemote is not installed or function does not exist.", -1, whichFunc),,, true)
            return null
        }
        if !winExt.ExistRegex("Core Functionality.ahk",,,, true) {
            errorLog(Error("Core Functionality.ahk is not open but is required.", -1),,, true)
            return null
        }

        checkAE := WinGet.AEName()
        checkType := (Type(checkAE) != "Object")
        if !checkAE || checkType
            return null
        checkTitle := (checkAE.winTitle = "" || !checkAE.wintitle), checkCanSave := (checkAE.titleCheck = null)
        if checkTitle || checkCanSave {
            return null
        }

        if A_ScriptName != "Core Functionality.ahk" {
            props := CLSID_Objs.loadProp("ae", ["remoteActiveCEP", "__cepOpen"])
            remoteCEPState := props["remoteActiveCEP"]
            this.__cepOpen := props["__cepOpen"]
            if remoteCEPState = "loading" {
                notifyExt.showIfNotExist("aeSocketConnectionErrorCEP",, "Socket connection to CEP plugin still being established. Please wait.", 'C:\Windows\System32\imageres.dll|icon233',,, "theme=Dark DUR=3 show=Fade@250 hide=Fade@250 maxW=400 bdr=Red")
                return null
            }
            if !remoteCEPState {
                errorLog(Error("A socket connection could not be established to CEP plugin", -1),, false)
                notifyExt.showIfNotExist('aeSocketConnectionErrorCEP',, "A socket connection could not be established to CEP plugin", 'C:\Windows\System32\imageres.dll|icon233',,, "theme=Dark DUR=3 show=Fade@250 hide=Fade@250 maxW=400 bdr=Red")
                return null
            }
        } else {
            if this.remoteActiveCEP = "loading" {
                notifyExt.showIfNotExist("aeSocketLoadingCEP",, "Socket connection to CEP plugin still being established. Please wait.", 'C:\Windows\System32\imageres.dll|icon233',,, "theme=Dark DUR=3 show=Fade@250 hide=Fade@250 maxW=400 bdr=Red")
                return null
            }
            if !this.remoteActiveCEP {
                errorLog(Error("A socket connection could not be established to CEP plugin", -1),, false)
                notifyExt.showIfNotExist('aeSocketConnectionErrorCEP',, "A socket connection could not be established to CEP plugin", 'C:\Windows\System32\imageres.dll|icon233',,, "theme=Dark DUR=3 show=Fade@250 hide=Fade@250 maxW=400 bdr=Red")
                return null
            }
        }

        if !this.__cepOpen {
            checkPanelCommand := Format("http://localhost:{2}/{1}", "isPanelOpen", this.portCEP)
            isPanelOpen := cmd.httpGet(checkPanelCommand, true)
            if isPanelOpen == null || isPanelOpen != '{"message":"ok.","result":"true"}' {
                errorLog(MethodError("AERemote CEP panel is not open."), isPanelOpen)
                notifyExt.showIfNotExist('aePanelNotOpenCEP',, "AERemote CEP panel is not open.", 'C:\Windows\System32\imageres.dll|icon233',,, "theme=Dark DUR=3 show=Fade@250 hide=Fade@250 maxW=400 bdr=Red")
                return null
            }
            this.__cepOpen := true
            CLSID_Objs.writeProp("ae", "__cepOpen", true)
        }

        ;// param check needs to happen later as it needs to retrieve the json object from the plugin
        if !this.__checkRemoteParams(whichFunc, params, "cep") {
            errorLog(TargetError("User passed incorrect Parameters to function.", -2, whichFunc),,, true)
            return null
        }

        paramsString := this.__sanitiseParams(params)
        sendcommand := paramsString != "" ? Format('http://localhost:{3}/{1}?{2}', whichFunc, String(paramsString), this.portCEP) : Format("http://localhost:{2}/{1}", whichFunc, this.portCEP)
        getResp := cmd.httpGet(sendcommand, runAsync)

        if getResp == null || InStr(getResp, "Failed to connect to localhost") {
            ;// will sometimes still fire after AE is closed
            if WinExist(this.winTitle) {
                errorLog(Error("1. Unable to connect to localhost server. AERemote Extension may not be running.", -1))
                notifyExt.showIfNotExist('aeFailedResponseCEP',, "Unable to connect to localhost server. AERemote CEP Extension may not be running.", 'C:\Windows\System32\imageres.dll|icon233',,, "theme=Dark DUR=3 show=Fade@250 hide=Fade@250 maxW=400 bdr=Red")
            }
            else
                errorLog(Error("1. remoteFunc was called but AE no longer appears to be open.", -1))
            return null
        }
        try parse := JSON.parse(getResp)
        catch {
            if WinExist(this.winTitle) ;// will sometimes still fire after ae is closed
                errorLog(Error("2. Unable to connect to localhost server. AERemote Extension may not be running."),, true)
            else
                errorLog(Error("2. remoteFunc was called but AE no longer appears to be open.", -1))
            return null
        }
        switch {
            case (!parse.has("result") && parse.has("message")):
                errorLog(ValueError(parse["message"],-1), whichFunc "_" paramsString)
                MsgBox("ae.__remoteCEP() failed.`n`nMessage: " parse["message"] "`nPassed Params:" paramsString)
                return false
            case parse.has("result") && parse["result"] != "true" && parse["result"] != "false":
                return parse["result"]
            case parse.has("result") && isBool(parse["result"]):
                return(parse["result"] = "true" ? true : false)
            default:
                return((parse.has("result")) ? parse["result"] : false)
        }
    }

    /**
     * This function checks for the existence of [AERemote](https://github.com/Tomshiii/PremiereRemote/tree/AE). Can also check for the existence of a specific function within the `index.tsx` file~, or desired UXP `ts` file~
     * @param {String} [checkFunc=""] if `cepOrUXP` is set to `cep`; the name of the function you wish to check for~, else; the `filename/functionname` ie, `custom/addMatchedAdjustmentLayers`~
     * @param {String} [cepOrUXP=cep] determine whether to check CEP functions ~or UXP functions. Must be either `cep` or `uxp`~
     * @returns {Boolean}
     */
    static __checkAERemoteDir(checkFunc := "", cepOrUXP := "cep") {
        switch cepOrUXP, 0 {
            case "cep":
                this.__isRemoteInstalled()
                if this.__cepInstalled != true
                    return false
                return (this.__cepInstalled = true && this.__checkAERemoteFunc(checkFunc, cepOrUXP) ? true : false)
            case "uxp":
                this.__isUXPInstalled()
                if this.__uxpInstalled != true
                    return false
                if checkFunc != ""
                    return (this.__checkAERemoteFunc(checkFunc, "uxp") ? true : false)
                return true
        }
    }

   /**
     * This function checks the [AERemote](https://github.com/Tomshiii/PremiereRemote/tree/AE) `index` file for the desired function
     * @param {String | Array} checkFunc the function name (or an array of function names) you wish to search for. ie `projPath`, or `["projPath", "isSelected"]`
     * @param {String} [cepOrUXP=cep] determine whether to check CEP functions. Must be `cep`
     * @param {Boolean} [alerts=true] determines whether `Notify` alerts will appear for certain failures
     * @returns {Boolean}
     */
    static __checkAERemoteFunc(checkFunc, cepOrUXP := "cep", alerts := true) {
        switch cepOrUXP, 0 {
            case "cep":
                this.__isRemoteInstalled()
                if this.__cepInstalled != true {
                    errorLog(TargetError("AERemote CEP is not installed.", -2),,, true)
                    notifyExt.showIfNotExist('aeCEPNotInstalled',, "AERemote CEP is not installed.", 'C:\Windows\System32\imageres.dll|icon233',,, "theme=Dark DUR=3 show=Fade@250 hide=Fade@250 maxW=400 bdr=Red")
                    return false
                }
                try {
                    open := json.parse(cmd.httpGet(Format("http://localhost:{1}/isPanelOpen", this.portCEP)))
                    if open["result"] != "true" && open["result"] != true {
                        errorLog(MethodError("AERemote CEP panel isn't open.", -1))
                        if alerts = true
                            notifyExt.showIfNotExist('aeCEPNotOpen',, "AERemote CEP Panel is not open.", 'C:\Windows\System32\imageres.dll|icon233',,, "theme=Dark DUR=3 show=Fade@250 hide=Fade@250 maxW=400 bdr=Red")
                        return false
                    }
                } catch {
                    errorLog(MethodError("AERemote CEP panel isn't open.", -1))
                    if alerts = true
                        notifyExt.showIfNotExist('aeCEPNotOpen',, "AERemote CEP Panel is not open.", 'C:\Windows\System32\imageres.dll|icon233',,, "theme=Dark DUR=3 show=Fade@250 hide=Fade@250 maxW=400 bdr=Red")
                    return false
                }
                if !this.__cepFuncMap {
                    if !this.__setCEPfuncs()
                        return false
                }
                switch Type(checkFunc), 0 {
                    case "string": return this.__cepFuncMap.Has(checkFunc)
                    case "array":
                        for v in checkFunc {
                            if !this.__cepFuncMap.Has(v)
                                return false
                        }
                        return true
                }
            case "uxp":
                this.__isUXPInstalled()
                if this.__uxpInstalled != true {
                    errorLog(TargetError("AERemote UXP is not installed.", -2),,, true)
                    notifyExt.showIfNotExist('aeUXPNotInstalled',, "AERemote UXP is not installed.", 'C:\Windows\System32\imageres.dll|icon233',,, "theme=Dark DUR=3 show=Fade@250 hide=Fade@250 maxW=400 bdr=Red")
                    return false
                }
                try {
                    open := cmd.httpGet(Format("http://localhost:{2}/{1}", "ae/custom/isPanelOpen", this.portUXP))
                    if open != '"uxp visible=true"' && open != true {
                        errorLog(MethodError("AERemote UXP panel isn't open.", -1))
                        if alerts = true
                            notifyExt.showIfNotExist('aeUXPNotOpen',, "AERemote UXP Panel is not open.", 'C:\Windows\System32\imageres.dll|icon233',,, "theme=Dark DUR=3 show=Fade@250 hide=Fade@250 maxW=400 bdr=Red")
                        return false
                    }
                } catch {
                    errorLog(MethodError("AERemote UXP panel isn't open or communicating with the panel failed.", -1))
                    if alerts = true
                        notifyExt.showIfNotExist('aeUXPNotOpen',, "AERemote UXP Panel is not open or communicating with the panel failed.", 'C:\Windows\System32\imageres.dll|icon233',,, "theme=Dark DUR=3 show=Fade@250 hide=Fade@250 maxW=400 bdr=Red")
                    return false
                }
                if !this.__getUXPRegistry() {
                    errorLog(MethodError("Could not retrieve the AERemote UXP function registry.", -1))
                    return false
                }
                switch Type(checkFunc), 0 {
                    case "string": return !!this.__getUXPFuncInfo(checkFunc)
                    case "array":
                        for v in checkFunc {
                            if !this.__getUXPFuncInfo(v)
                                return false
                        }
                        return true
                }
                return false
        }
    }

    /** retrieves all CEP functions from the plugin, stores them in `__cepFuncMap` along with all parameters */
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
     * check the parameters passed to a `__remoteCEP` method to ensure the user has passed them correctly. UXP parameters are handled by `AdobeRemoteUXP.__checkUXPParams()`
     * @param {String} [whichFunc] the `whichFunc` parameter passed to `__remoteCEP()`
     * @param {Array} [params] an array of params passed to `__remoteCEP()`
     * @param {String} [cepOrUXP=cep] determine whether to check CEP functions or UXP functions. Must be either `cep` or `uxp`
     * @returns {Boolean}
     */
    static __checkRemoteParams(whichFunc, params, cepOrUXP := "cep") {
        switch cepOrUXP, 0 {
            case "uxp": return this.__checkUXPParams(whichFunc, params)
            case "cep":
                if !this.__setCEPfuncs()
                    return false
                if !this.__cepFuncMap.Has(whichFunc)
                    return false
                return this.__validateRemoteParams(whichFunc, this.__cepFuncMap[whichFunc]["params"], params, "`ncepOrUXP: cep")
        }
        return false
    }

    /**
     * @param {String} [title=unset]
     * @returns {Boolean}
     */
    static setShinsIMG(title?) {
        if !IsSet(title) {
            getTitle := WinGet.aeName()
            checkType := (Type(getTitle) != "Object")
            checkTitle := isObjHasProp(getTitle, "winTitle", false) && isObjHasProp(getTitle, "titleCheck", null) && isObjHasProp(getTitle, "saveCheck", null)
            if !getTitle || checkType || !checkTitle {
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
            this._scan.WindowScale := getWindowScale(this._scan.hwnd)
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
            this._scan.WindowScale := getWindowScale(this._scan.hwnd)
            try this._scan.Update()
            catch {
                errorLog(MethodError("ShinsImageScanClass failed to update. Was set but different values were present.", -1), Format("title: {} || hwnd: {}", title, this._scan.hwnd))
                return false
            }
            return true
        }
        try this._scan.Update(), this._scan.WindowScale := getWindowScale(this._scan.hwnd)
        catch {
            errorLog(MethodError("ShinsImageScanClass failed to update. Was already set", -1), Format("title: {} || hwnd: {}", title, this._scan.hwnd))
            return false
        }
        return true
    }

    /**
     * Calls a `AERemote` function to directly save the current project.
     * @param {Boolean} [andWait=true] determines whether you wish for the function to wait for the `Save Project` window to open/close. (This is simply to get information returned to you, it should be noted that the thread will still halt until the `AERemote` save function has completed)
     * @param {Boolean} [continueOnBusy=false] determine whether to continue with a save attempt even if AE may be busy
     * @returns {Boolean/String}
     * - `true`              : successful
     * - `false`             : `AERemote`/`save` func/`projPath` not found/save attempt fails (server not running)
     * - `"timeout"`         : the save project window opened but never closed
     * - `"timeout_nosave"`  : the save project window never opened
     * - `"busy"`            : another window may be open in AE that could cause saving to fail
     */
    static save(andWait := true, continueOnBusy := false) {
        if !isBool(andWait) || !isBool(continueOnBusy) {
            errorLog(TypeError("Incorrect Parameter Type"),,, true)
            return false
        }
        ;// the below windows will halt or delay the save process if they exist
        ; waitSave := "(?:) " this.winTitle
        haltSave := "(?:" this.windowLocale_SaveProj ") " this.winTitle
        if winExt.ExistRegex(haltSave)
            return "busy"
        /* if winExt.ExistRegex(waitSave) {
            if !winExt.WaitCloseRegex(waitSave,, 10)
                return "busy"
        } */
        aeWindow := WinGet.AEName()
        if !aeWindow || Type(aeWindow) != "Object"
            || (!aeWindow.HasProp("winTitle") || aeWindow.winTitle = "")
            && !aeWindow.HasProp("titleCheck") && !aeWindow.HasProp("saveCheck") {
            errorLog(UnsetError("ae.save() was unable to determine the title of the After Effects window"), "The user may not have the correct year set within the settings", 1)
            return false
        }
        try {
            procName  := WinGetProcessName(aeWindow.winTitle)
            procClass := WinGetClass(aeWindow.winTitle)
        } catch {
            ;// ae may have crashed
            return false
        }
        if !continueOnBusy {
            isAE     := (procName = "AfterFX.exe" || procName = "AfterFX (Beta).exe")
            badClass := !(procClass ~= "^AE_CApplication_\d{2}(\.\d+)*$")
            if isAE && badClass
                return "busy"
        }

        if !this.__checkAERemoteFunc("save")
            return false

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
        onClose(*) => state.hasClosed := true

        saved := false
        try {
            try WinEvent.Exist(onAppear, saveTitle)
            try WinEvent.Close(onClose, saveTitle)

            blocker.On(false)
            SetTimer(unblock, -1500) ;// failsafe in case AE hangs / the dialog never shows
            saved := this.__remoteCEP("save", true)
        } finally {
            SetTimer(unblock, 0)
            blocker.Off()
            try WinEvent.Stop("Exist", saveTitle)
            try WinEvent.Stop("Close", saveTitle)
        }

        if !saved || saved == null
            return false
        if !andWait
            return true

        ;// verify if dialog opened/closed
        if !state.hasAppeared
            return "timeout_nosave"
        if !state.hasClosed
            return "timeout"

        return true
    }

    /**
     * A weaker version of the Premiere_RightClick.ahk script. Set this to a button (mouse button ideally, or something obscure like ctrl + capslock). This function uses a few imagesearches to determine the position of the timeline - NOTE: The imagesearches are still somewhat reliant on the way I have AE setup (I divide some coord ranges to save time on first use), you may need to adjust these if your aetimeline is in a non standard place
     */
    static timeline()
    {
        coord.s()
        MouseGetPos(&xpos, &ypos)
        if !this.__setTimelineValues() {
            SendInput("{" A_ThisHotkey "}")
            return
        }

        MouseGetPos(&newX, &newY)
        if(xpos > this.p_timelineX && xpos < this.p_timelineX2) && (ypos > this.p_timelineY && ypos < this.p_timelineY2) {
            block.On()
            if newX > this.p_timelineX && newX < this.p_timelineX2
                xpos := newX
            MouseMove(xpos, this.p_timelineY) ;this will warp the mouse to the top part of your timeline defined by &timeline
            SendInput("{Click Down}")
            MouseMove(xpos, ypos)
            block.Off()
            keys.allWait()
            SendInput("{Click Up}")
        }
    }

    /**
     * This function is to quickly input a command into one of the properties of After Effects
     * @param {String} command The command you wish to input
     * @param {Boolean} delete Whether you need the function to delete an extra '(' or ']' that may get automatically generated by AE as the command is input
     */
    static wiggle(command, delete := true)
    {
        CaretGetPos(&findx)
        if findx = ""
            {
                tool.Cust("Couldn't find the caret which indicates you aren't ready to type something`nTo prevent any unintended inputs being sent to AE none will be sent", 3.0)
                errorLog(UnsetError("Couldn't determine the caret position.", -1, findx)
                            , "This indicates the user isn't ready to type anything.")
                return
            }
        SendInput("^a" "{BackSpace}")
        SendInput(command)
        sleep 500
        if delete
            SendInput("{Del}")
        SendInput("{NumpadEnter}")
    }

    /**
     * Sets the zoom state of the current viewer
     * @param {String | Number} [zoom="fitUpTo100"] `fit`, `fitUpTo100`, or a number from `1` to `1600`. These are language neutral - no need to know what the menu entries are called in your locale. For backwards compatibility the menu entry names (`Fit`, `Fit up to 100%`) are also accepted, in either English or the user's locale.
     * @returns {Boolean}
     */
    static setViewerZoom(zoom := "fitUpTo100") {
        zoom  := this.__resolveZoom(zoom)
        isFit := (zoom = "fit" || zoom = "fitUpTo100")
        if !isFit && (!IsNumber(zoom) || zoom < 1 || zoom > 1600) {
            errorLog(TypeError("Incorrect Parameter type in Parameter #1", -1, zoom),,, true)
            return false
        }

        if this.__checkAERemoteFunc("setViewerZoom", "cep", false) && !isFit {
            if this.__remoteCEP("setViewerZoom", false, "zoom=" Number(zoom)) = true
                return true
        }

        ;// AERemote unavailable, function not registered yet, or the Fit menu lookup failed
        return this.__uiaSetZoom(zoom)
    }

    /**
     * Normalises the `zoom` param of `setViewerZoom()` into either `fit`, `fitUpTo100`, or whatever was passed in (so numbers can be validated by the caller). Accepts the language neutral values, the English menu entry names, and the menu entry names in the user's locale.
     * @param {String | Number} zoom
     * @returns {String | Number}
     */
    static __resolveZoom(zoom) {
        if IsNumber(zoom)
            return zoom
        zoom := Trim(String(zoom))
        if zoom = "fit" || (this.buttLocale_Fit != "" && zoom = this.buttLocale_Fit)
            return "fit"
        if zoom = "fitUpTo100" || zoom = "Fit up to 100%" || (this.buttLocale_FitUpTo100 != "" && zoom = this.buttLocale_FitUpTo100)
            return "fitUpTo100"
        return zoom
    }

    static __uiaSetZoom(zoom) {
        if !WinActive(this.winTitle)
            switchTo.AE()
        aeName := WinGet.AEName()
        checkType := (Type(aeName) != "Object")
        if !aeName || checkType
            return false
        checkTitle := (aeName.winTitle = "" || !aeName.wintitle), checkCanSave := (aeName.titleCheck = null)
        if checkTitle || checkCanSave {
            return false
        }
        aeWin := UIA.ElementFromHandle(aeName.winTitle A_Space this.winTitle,, false)
        coord.s()
        origMouse := obj.MousePos()
        SetMouseDelay(0)
        magPercentLocale := aeDict.loc("$$$/AE/CompItemButtonBar/Tooltip/MagnificationPercentage", "after_effects_{locale}.dat", "Magnification percentage. ")
        magPercentLocale :=  SubStr(magPercentLocale, 1, InStr(magPercentLocale, A_Space)-2)
        if zoom = "fit" || zoom = "fitUpTo100" {
            ;// we need to resort to manually clicking and opening the dropdown
            ;// because if we don't ae will throw up an error window complaining
            try {
                origCoords := obj.MousePos()
                tZoom  := (zoom = "fit") ? this.buttLocale_Fit : this.buttLocale_FitUpTo100
                combo := aeWin.FindElement({Type:50003, Name:magPercentLocale, matchmode:"Substring"})
                combo.Click()

                if !WinWait("OS_PopupWindow" A_Space ae.winTitle,, 3) {
                    ;//
                    return false
                }
                newHandle := UIA.ElementFromHandle("OS_PopupWindow" A_Space ae.winTitle,, false)
                dropdown := newHandle.FindElement({Type: 50020, Name:tZoom})
                MouseMove(dropdown.location.x, dropdown.Location.y, 0)
                SendInput("{LButton}")
                MouseMove(origCoords.x, origCoords.y, 0)
                return true
            } catch {
                MouseMove(origCoords.x, origCoords.y, 0)
                return false
            }
        }

        try {
            editTextBox := aeWin.FindElement({Type:50004, Name:magPercentLocale, matchmode:"Substring"})
            percent := editTextBox.WalkTree("+1") ;// finds {Type: 50020, Name:"%"}
        } catch {
            return false
        }

        MouseMove(percent.Location.x - 10, editTextBox.Location.y + 5)
        SendInput("{Click}")
        MouseMove(origMouse.x, origMouse.y)

        try editText := aeWin.FindElements({Type:50004, Name:"OS_EditText"})
        catch {
            return false
        }

        el := false
        for v in editText {
            for child in v.children {
                if InStr(child.Name, magPercentLocale) {
                    el := child
                    break 2
                }
            }
        }
        if !el
            return false
        el.value := zoom
        SendInput("{Enter}")
        return true
    }

    /**
     * Checks the api to determine if a clip is selected
     * @param {Boolean | String} [single=false] `true`/`false`/`'multi'`
     * @returns {Boolean | null}
     */
    static isClipSelected(single := false) {
        if !this.__checkAERemoteFunc(["isSelected", 'isSelectedSingle', 'isSelectedMultiple'])
            return null
        switch single, 0 {
            case false:   which := 'isSelected'
            case true:    which := 'isSelectedSingle'
            case "multi": which := 'isSelectedMultiple'
        }
        if !IsSet(which)
            return null
        selected := this.__remoteCEP(which)
        ;// `__remoteCEP()` returns `null` on failure, which is truthy, so compare both states
        return !(selected == false || selected == null)
    }

    /** A function to simply copy the current anchor point coordinates and transfer them to the position value. This function is designed for use in the `Transform` Effect and not the motion tab. */
    static anchorToPosition() {
        cepSync := this.__remoteCEP('anchorToPosition')
        if cepSync = true
            return
        selected := this.isClipSelected()
        if !selected || selected == null {
            errorLog(TargetError("No clip selected.", -1))
            return
        }
        ;// check to see if the user is in a text field
        if !CaretGetPos(&carx, &cary) {
            tool.Cust("The user is not currently within a text field")
            return
        }
        clipb := clip.clear()
        if !clip.copyWait(clipb.storedClip)
            return
        blocker := block_ext()
        blocker.On()
        anch1 := A_Clipboard
        clip.clear()
        SendEvent("{Tab}")
        if !clip.copyWait(clipb.storedClip) {
            blocker.Off()
            return
        }
        anch2 := A_Clipboard
        delaySI(50, "{Tab}", anch1, "{Tab}", anch2, "{Enter}")
        clip.delayReturn(clipb.storedClip)
        blocker.Off()
    }

    /**
     * Uses UIA to determine if the desired tool is selected. This function may fail if the desired tool is not visible on the screen.
     * @param {String} [toolName] the tool you wish to check. Language neutral keys (listed in `toolKeys`) are preferred; ie. `selectionTool`, `handTool`, `zoomTool`, `orbitTool`, `panUnderCursorTool`, `dollyTool`, `rotationTool`, `panBehindTool`, `rectangleTool`, `cubeTool`, `penTool`, `textTool`, `brushTool`, `cloneTool`, `eraserTool`, `objectMatteTool`, `puppetTool`. The English name (ie. `Hand Tool`) and the name in the user's locale (ie. `Handwerkzeug`) are also accepted - whichever is passed is translated to the user's locale before UIA is searched.
     * @param {Boolean} [returnObj=false]
     * @returns {null | Boolean | Object}
     * if `returnObj` is `false`;
     *   - returns `null` when; AE window cannot be determined, AE window is not active, UIA cannot find the `ToolsTab` or the desired tool's button.
     *   - Else returns `true`/`false`
     * if `returnObj` is `true`;
     *   - returns `{error: true, selected: null, toolEl: null, tool:null, aeUIA: null}` when; AE window cannot be determined, AE window is not active, UIA cannot find the `ToolsTab` or the desired tool's button.
     *   - Else returns `{error: false, selected: Boolean, toolEl: UIA.IUIAutomationElement, tool: UIA.IUIAutomationElement, aeUIA: UIA.IUIAutomationElement}`
     */
    static isToolSelected(toolName, returnObj := false) {
        try n := WinGet.AEName()
        ;// `WinGet.AEName()` returns `false` (not an error) when AE isn't open, so bail before `n.winTitle` is used
        if !IsSet(n) || !n || Type(n) != "Object" || !isObjHasProp(n, 'winTitle', false)
            || (!WinActive(this.winTitle) && !WinActive(this.class)) {
            return (returnObj=false) ? null : {error: true, selected: null, toolEl: null, tool: null, aeUIA: null}
        }
        engName := this.__englishTool(toolName)
        if engName = "" || !this.toolsMap.Has(engName) {
            errorLog(TargetError("Desired tool does not exist", -1, toolName))
            return (returnObj=false) ? null : {error: true, selected: null, toolEl: null, tool: null, aeUIA: null}
        }
        aeUIA := UIA.ElementFromHandle(n.winTitle " " this.winTitle,, false)
        try toolsTab := aeUIA.FindElement({Type:50033, Name: "ToolsTab"})
        catch {
            errorLog(TargetError("Failed to find the Tools Tab", -1))
            return (returnObj=false) ? null : {error: true, selected: null, toolEl: null, tool: null, aeUIA: null}
        }
        localName := this.__localTool(engName)
        try tool := toolsTab.FindElement({Type:50000, Name:localName, matchmode:"Substring"})
        catch {
            errorLog(TargetError("Failed to find the desired tool", -1, engName " (" localName ")"))
            return (returnObj=false) ? null : {error: true, selected: null, toolEl: null, tool: null, aeUIA: null}
        }
        toolBool := (tool.Value = "Selected") ? true : false
        return (returnObj = false ? toolBool : {error: false, selected: toolBool, toolbarEl: toolsTab, tool: tool, aeUIA: aeUIA})
    }

    /**
     * Language neutral tool keys accepted by `isToolSelected()`/`selectTool()` (mirrors the `selectionTool` style keys used by `Prem.selectTool()`). Each maps to the English name used as the key in `toolsMap`.
     */
    static toolKeys := Map(
        "selectionTool",       "Selection Tool",
        "handTool",            "Hand Tool",
        "zoomTool",            "Zoom Tool",
        "orbitTool",           "Orbit Around Cursor Tool",
        "panUnderCursorTool",  "Pan Under Cursor Tool",
        "dollyTool",           "Dolly Towards Cursor Tool",
        "rotationTool",        "Rotation Tool",
        "panBehindTool",       "Pan Behind (Anchor Point) Tool",
        "rectangleTool",       "Rectangle Tool",
        "cubeTool",            "Cube Tool",
        "penTool",             "Pen Tool",
        "textTool",            "Horizontal Type Tool",
        "brushTool",           "Brush Tool",
        "cloneTool",           "Clone Stamp Tool",
        "eraserTool",          "Eraser Tool",
        "objectMatteTool",     "Object Matte Tool",
        "puppetTool",          "Puppet Position Pin Tool"
    )

    /**
     * Maps the English tool names to the dictionary key holding the tool's name in the user's locale. `isToolSelected()`/`selectTool()` resolve whatever they're given (a `toolKeys` key, the English name, or the locale name) to one of these English names with `__englishTool()`, then translate it with `__localTool()` before handing it to UIA.
     */
    static toolsMap := Map(
        "Selection Tool",                  "$$$/AE/Tool_Palette/LStr/0002",
        "Hand Tool",                       "$$$/AE/Tool_Palette/LStr/0042",
        "Zoom Tool",                       "$$$/AE/Tool_Palette/LStr/0044",
        "Orbit Around Cursor Tool",        "$$$/AE/Tool_Palette/LStr/0100",
        "Pan Under Cursor Tool",           "$$$/AE/Tool_Palette/LStr/0106",
        "Dolly Towards Cursor Tool",       "$$$/AE/Tool_Palette/LStr/0111",
        "Rotation Tool",                   "$$$/AE/Tool_Palette/LStr/0004",
        "Pan Behind (Anchor Point) Tool",  "$$$/AE/Tool_Palette/LStr/0006",
        "Rectangle Tool",                  "$$$/AE/Tool_Palette/LStr/0030",
        "Cube Tool",                       "$$$/AE/Tool_Palette/LStr/0128",
        "Pen Tool",                        "$$$/AE/Tool_Palette/LStr/0014",
        "Horizontal Type Tool",            "$$$/AE/Tool_Palette/LStr/0038",
        "Brush Tool",                      "$$$/AE/Tool_Palette/LStr/0022",
        "Clone Stamp Tool",                "$$$/AE/Tool_Palette/LStr/0026",
        "Eraser Tool",                     "$$$/AE/Tool_Palette/LStr/0028",
        "Object Matte Tool",               "$$$/AE/Tool_Palette/LStr/0072",
        "Puppet Position Pin Tool",        "$$$/AE/Tool_Palette/LStr/0060"
    )

    /** dictionary keys for the type tools. UIA is searched for both as the toolbar groups them together */
    static __typeToolKeys := Map("Horizontal Type Tool", "$$$/AE/Tool_Palette/LStr/0038", "Vertical Type Tool", "$$$/AE/Tool_Palette/LStr/0040")

    /**
     * Resolves a tool name to the English name used as the key in `toolsMap`/`__typeToolKeys`. Accepts a language neutral `toolKeys` key (ie. `handTool`), the English name (ie. `Hand Tool`), or the name in the user's locale (with or without the trailing hotkey UIA reports, ie. `Handwerkzeug (H)`).
     * @param {String} toolName
     * @returns {String} the English name, or an empty string if it couldn't be resolved
     */
    static __englishTool(toolName) {
        toolName := Trim(RegExReplace(toolName, "\s\([^)]*\)$"))
        for key, engName in this.toolKeys {
            if toolName = key
                return engName
        }
        for engName in this.toolsMap {
            if toolName = engName
                return engName
        }
        for engName in this.__typeToolKeys {
            if toolName = engName
                return engName
        }
        ;// not neutral/English - check the user's locale
        for engName in this.toolsMap {
            if toolName = this.__localTool(engName)
                return engName
        }
        for engName in this.__typeToolKeys {
            if toolName = this.__localTool(engName)
                return engName
        }
        return ""
    }

    /**
     * Returns the name of a tool in the user's locale (as UIA will see it), falling back to the English name if it can't be found
     * @param {String} toolName the English name of the tool, eg. `Hand Tool`. Must exist in `toolsMap` or `__typeToolKeys`
     * @returns {String}
     */
    static __localTool(toolName) {
        key := this.toolsMap.Has(toolName) ? this.toolsMap[toolName] : this.__typeToolKeys[toolName]
        return aeDict.loc(key, "after_effects_{locale}.dat", toolName)
    }

    /**
     * This function will attempt to select the desired tool using UIA.
     * @param {String} [toolName=selectionTool] the tool you wish to select. Language neutral keys (listed in `toolKeys`) are preferred; ie. `selectionTool`, `handTool`, `zoomTool`, `orbitTool`, `panUnderCursorTool`, `dollyTool`, `rotationTool`, `panBehindTool`, `rectangleTool`, `cubeTool`, `penTool`, `textTool`, `brushTool`, `cloneTool`, `eraserTool`, `objectMatteTool`, `puppetTool`. The English name (ie. `Hand Tool`) and the name in the user's locale (ie. `Handwerkzeug`) are also accepted - whichever is passed is translated to the user's locale before UIA is searched.
     * @returns {null | Boolean}
     */
    static selectTool(toolName := "selectionTool") {
        engName := this.__englishTool(toolName)
        if engName = "" || !this.toolsMap.Has(engName) {
            errorLog(TargetError("Desired tool does not exist", -1, toolName))
            return null
        }
        obj := this.isToolSelected(engName, true)
        if obj.error
            return null
        if obj.selected
            return true

        ;// switching away from the Type tool: commit any text edit first otherwise AE will hard crash
        if !InStr(engName, "Type Tool") {
            try {
                typeSelected := false
                for typeName in this.__typeToolKeys {
                    try typeTool := obj.toolbarEl.FindElement({Type:50000, Name:this.__localTool(typeName), matchmode:"Substring"})
                    catch
                        continue
                    if typeTool.Value = "Selected" {
                        typeSelected := true
                        break
                    }
                }
                if typeSelected {
                    obj.aeUIA.FindElement({Type: 50033, Name: "AE Composition"}).SetFocus()
                    sleep 25
                    SendInput("{NumpadEnter}")
                    Sleep 50
                }
            } catch as e {
                errorLog(e)
                return false
            }
        }

        try obj.tool.Invoke()
        catch {
            errorLog(TargetError("Failed to click the select tool.", -1, toolName))
            return false
        }
        return true
    }

    /**
     * Uses UIA to determine the name of the currently active panel.
     * @returns {String | false}
     */
    static getActivePanelName() {
        static PANE_TYPE   := 50033
        static DOC_TYPE    := 50030
        static WINDOW_TYPE := 50032
        static CEP_CLASS   := "WC_PLUGPLUG_HTMLEXTENSION_CLASS_NAME"

        try n := WinGet.AEName()
        if !WinActive(ae.winTitle) && !WinActive(ae.class) && (IsSet(n) && isObjHasProp(n, 'wintitle', false) && n.wintitle != "") {
            return false
        }

        try focusedEl := UIA.GetFocusedElement()
        if !IsSet(focusedEl) || !focusedEl
            return false

        el := focusedEl
        panelName := ""
        loop {
            try elType := el.Type
            catch
                elType := 0
            try elName := el.Name
            catch
                elName := ""

            if (elName != "" && (elType = PANE_TYPE || elType = DOC_TYPE || elType = WINDOW_TYPE)) {
                panelName := elName
                break
            }

            try parentEl := el.Parent
            catch
                parentEl := ""
            if !IsSet(parentEl) || !parentEl
                break

            el := parentEl
        }

        if (panelName = "")
            return false

        ; CEP panels sometimes report focus at the outer window frame, whose Name
        ; is the internal extension ID rather than the display title. When that
        ; happens, drill down to the actual CEP-class pane and use its Name instead.
        if (SubStr(panelName, 1, 17) = "AE CEP Extension-") {
            try cepPane := el.FindFirst({ClassName: CEP_CLASS}, 4)
            catch
                cepPane := ""
            if (cepPane) {
                try cepName := cepPane.Name
                catch
                    cepName := ""
                if (cepName != "")
                    panelName := cepName
            }
        }

        switch {
            case SubStr(panelName, 1, 3) = "AE " && SubStr(panelName, 4, 3) != "CEP":
                return SubStr(panelName, 4)
            case SubStr(panelName, 1, 5) = "AEGP_":
                return SubStr(panelName, 6)
            case SubStr(panelName, 1, strPos := StrLen("Adobe Scripting-")) = "Adobe Scripting-":
                p := SubStr(panelName, strPos+1)
                return (SubStr(p, -4, 4) = ".jsx") ? SubStr(p, 1, StrLen(p)-4) : p
            default: return panelName
        }
    }

    /**
     * Check for a window containing a class used by windows to denote that a file select/dir select GUI is open (ie. a save window)
     * @returns {Boolean} true if the window **doesn't** exist or false if it does
     */
    static __checkDialogueClass() {
        if WinExist("ahk_class #32770 ahk_exe AfterFX.exe") || WinExist("ahk_class #32770 ahk_exe AfterFX (Beta).exe") {
            return false
        }
        return true
    }

    /**
     * Determines if a window exists that may indicate AE is busy. ie; "Save Project", "Save As", etc
     * @returns {Boolean}
     */
    static __busyWindows() {
        busyWins := [this.windowLocale_SaveProj, this.windowLocale_SaveAs, this.windowLocale_ImportFile, this.windowLocale_ImportMulti, this.windowLocale_ImportPrem, this.windowLocale_ImportVanish, this.windowLocale_NewPlaceholder, this.windowLocale_SolidSettings, this.windowLocale_CompSettings, this.windowLocale_KbdShortcuts, this.windowLocale_Prefs, this.windowLocale_Open, this.windowLocale_OpenProj, this.windowLocale_ObjMatte]
        for v in busyWins {
            if WinExist(v A_Space this.winTitle)
                return true
        }
        return false
    }

    /**
     * Determines if After Effects exists and a Project is open. Can optionally require After Effects to be the active window
     * @param {Array} [additionalIgnore=[]] An of winTitle's to exist to also check if they exists. `mustBeActive` must be set to `true` for this parameter to do anything
     * @param {Boolean} [mustBeActive=false] Determines if After Effects must be active to return a `true` value. Defaults to `false`
     * @returns {Boolean}
     */
    static existsAndActive(additionalIgnore := [], mustBeActive := false) {
        ;// checking for save dialogue box
        dialogueClass := this.__checkDialogueClass()
        busyWindows   := this.__busyWindows()
        if !dialogueClass || busyWindows
            return false

        ;// getting window title/information
        aeActive := WinActive(this.winTitle)
        if aeActive && mustBeActive {
            for v in additionalIgnore {
                if WinExist(v)
                    return false
            }
        }
        aeWindow     := WinGet.AEName()
        checkType    := (Type(aeWindow) != "Object")
        checkTitle   := isObjHasProp(aeWindow, "winTitle", false) && isObjHasProp(aeWindow, "titleCheck", null) && isObjHasProp(aeWindow, "saveCheck", null)
        if (mustBeActive && !aeActive) || !aeWindow || checkType || !checkTitle {
            errorLog(UnsetError("Unable to determine the title of the After Effects window"), "The user may not have the correct year set within the settings", 1)
            return false
        }
        return aeWindow
    }

    __Delete() {
        try WinEvent.Stop('Exist', this.windowLocale_SaveProj A_Space this.exeTitle)
        try WinEvent.Stop('Close', this.windowLocale_SaveProj A_Space this.exeTitle)
    }
}

class aeDict extends AdobeDict {
    ;// ====== `AdobeDict` configuration ======
    static __app := "ae"

    ;// ====== `AdobeDict` hooks ======
    static __getDictDir()         => ptf.ProgFi "\Adobe\Adobe After Effects " SubStr(A_YYYY, 1, 2) SubStr(AE.currentSetVer, 1, 2) "\Support Files\Dictionaries\"
    static __getWinTitle()        => AE.winTitle
    static __getInstalledLocale() => AE.__getAELocale()
    ;// the `en_US` dictionary is read from the backup copy rather than the AE install
    static __getLocaleFile(locale) => locale = "en_US" ? ptf.Backups "\Adobe Backups\After Effects\Dictionary Files\after_effects_en_US.dat" : ""
    static __getActiveLocale()    {
        if VerCompare(ae.currentSetVer, "v27.1") >= 0
            return AE.__remoteUXP('properties/getLocale')
        return ae.__remoteCEP('getLocale')
    }
}