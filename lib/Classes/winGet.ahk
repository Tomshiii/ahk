/************************************************************************
 * @description A class to contain a library of functions that interact with windows and gain information.
 * @author tomshi
 * @date 2026/11/30
 * @version 1.8.1
 ***********************************************************************/

; { \\ #Includes
#Include "%A_Appdata%\tomshi\lib"
#Include Classes\ptf.ahk
#Include Classes\tool.ahk
#Include Classes\block.ahk
#Include Classes\coord.ahk
#Include Classes\errorLog.ahk
#Include Classes\Mip.ahk
#Include Classes\Editors\Premiere.ahk
#Include Classes\null.ahk
#Include Functions\detect.ahk
; }

class WinGet {

    static __New() {
        ignoreText := ""
        for k, v in this.explorerIgnoreMap {
            ignoreText .= "ahk_class " k "|"
        }
        this.ignoreExplorerRegex := ignoreText
    }
    static UserSettings {
        get {
            try return CLSID_Objs.load("UserSettings")
            catch {
                return UserPref(true)
            }
        }
    }
    static ignoreExplorerRegex := ""

    /** A map containing common win explorer class names that some functions may wish to ignore */
    static explorerIgnoreMap := Mip(
        "Button", 1, "Shell_TrayWnd", 1, "NotifyIconOverflowWindow", 1,
        "Shell_SecondaryTrayWnd", 1, "Progman", 1, "TopLevelWindowForOverflowXamlIsland", 1,
        "SearchHost", 1, "XamlExplorerHostIslandWindow", 1, "ForegroundStaging", 1, "ThumbnailDeviceHelperWnd", 1, "#32768", 1, "tooltips_class32", 1, "SIBTranslucentLayer", 1, "SIBJumpView", 1, "Desktop User Picture", 1, "DV2ControlHost", 1
    )
    static explorerIgnoreExeMap := Mip("TabTip.exe", 1, "Microsoft.CmdPal.UI.exe", 1)
    static ahkIgnoreMap := Mip("tooltips_class32", 1, "#32768", 1, "AutoHotkeyGUI", 1, "AutoHotkey", 1)
    static otherIgnoreMap := Mip("Qt643QWindowPopupDropShadowSaveBits", 1, "SunAwtWindow", 1, "tooltips_class32", 1, "MozillaDropShadowWindowClass", 1)


    /**
     * This function is a helper function for a few other functions down below and removes repeat code
     * It compares the coordinates passed into it, to the coordinates of all monitors connected to the system
     * If the passed in coordinates are within one of the monitor coordinates, this function will return the monitor number as well as the monitor coordinates that the original coordinates are within
     */
    __Monitor(x, y)
    {
        numberofMonitors := SysGet(80)
        static attempt := 0
        loop numberofMonitors {
            try {
                MonitorGet(A_Index, &left, &Top, &Right, &Bottom)
                if (x > left && x < Right) && (y < Bottom && y > Top)
                    return {monitor: A_Index, left: left, right: right, top: top, bottom: bottom}
            }
        }
    }

    /**
     * This function will grab the monitor that the active window is currently within and return it as well as coordinate information in the form of a function object.
     *
     * *If a window is overlapping multiple monitors, this function may attempt to fullscreen the window first to get the correct monitor.*
     * @param {String} title? allows you to pass a custom winTitle into the function instead of using the currently active window
     * @returns {Object}
     * ```
     * window := winget.WinMonitor()
     * window.monitor      ;// returns monitor the window is within
     * window.left         ;// returns left x position
     * window.right        ;// returns right x position
     * window.top          ;// returns top y position
     * window.bottom       ;// returns bottom y position
     * ```
     */
    static WinMonitor(title?)
    {
        if !IsSet(title) || title = "A"
            this.Title(&title)
        loop {
            ;// attempt to determine the position of the window
            try WinGetPos(&x ,&y,,, title,, "Editing Checklist -")
            catch {
                errorLog(TargetError("Failed to determine the active window", -1))
                return false
            }
            ;// sometimes windows when fullscreened will be at -8, -8 and not 0, 0
            ;// so we just add 10 pixels to both variables to ensure we're in the correct monitor
            monObj := this().__Monitor(x + 10, y + 10)
            if !IsObject(monObj) {
                if A_Index > 2 {
                    errorLog(UnsetError("Failed to get information about the window/monitor relationship", -1)
                                , "The window may be overlapping monitors", 1)
                    return false
                }
                ;// if the window is overlapping multiple monitors, fullscreen it first then try again so it is only on the one monitor
                if !winget.isFullscreen(&testWin, title)
                    {
                        WinMaximize(title,, "Editing Checklist -")
                        continue
                    }
            }
            break
        }
        return {monitor: monObj.monitor, left: monObj.left, right: monObj.right, top:monObj.top, bottom: monObj.bottom}
    }

    /**
     * This function will grab the monitor that the mouse is currently within and return it as well as coordinate information in the form of a function object.
     * @param {Integer} x allows you to pass a custom x coordinate
     * @param {Integer} y allows you to pass a custom y coordinate
     *
     * *Both `x` & `y` have to be passed to the function to test a coordinate, otherwise the function will use the current mouse coordinates*
     * @returns {Object}
     * ```
     * ;mouse is within monitor 1 (2560x1440)
     * monitor := winget.MouseMonitor()
     * monitor.monitor      ;// returns 1
     * monitor.left         ;// returns 0
     * monitor.right        ;// returns 2560
     * monitor.top          ;// returns 0
     * monitor.bottom       ;// returns 1440
     * ```
     * @returns {Object} containing the monitor number, the left/right/top/bottom pixel coordinate
     */
    static MouseMonitor(x?, y?)
    {
        if !IsSet(x?) || !IsSet(y?) {
            coord.s()
            MouseGetPos(&x, &y)
        }
        monObj := this().__Monitor(x, y)
        if !IsObject(monObj)             {
            errorLog(TargetError("Failed to get the requested monitor", -1))
            return false
        }
        return {monitor: monObj.monitor, left: monObj.left, right: monObj.right, top:monObj.top, bottom: monObj.bottom}
    }


    /**
     * This function gets and returns the title for the current active window, autopopulating the `title` variable
     * @param {VarRef} title populates with the active window
     * @returns {String} returns the title
     */
    static Title(&title?)
    {
        try {
            check := WinGetProcessName("A")
            ignore := (check = "AutoHotkey64.exe") ? WinGetTitle(check) : ""
            title := WinGetTitle("A",, ignore)
            if !IsSet(title) || !title || title = "Program Manager" {
                ; title := WinGetTitle(check) ;// I think some prem functions more or less expect a false return if the "A" attempt doesn't populate to signify that another window within prem has focus
                ;// I just want to return early here to reduce false positive logging
                return false
            }
            if this.isProc(title)
                throw
            return title
        } catch {
            block.Off()
            errorLog(UnsetError("Couldn't determine the active window or you're attempting to interact with an ahk GUI", -1), "title: " (IsSet(title)? title "`n" check "`n" ignore : "title was not set"))
            return false
        }
    }

    /**
     * This function is designed to check what state the active window is in. If the window is maximised it will return 1, else it will return 0. It will also populate the `title` variable with the current active window
     * @param {VarRef} title is the active window, this function will populate the `title` variable with the active window
     * @param {String} window is if you wish to provide the function with the window instead of relying it to try and find it based off the active window, this paramater can be omitted
     * @returns {Boolean} returns whether the desired window is maximised. A return value of 1 means it is maximised
     */
    static isFullscreen(&title?, window := false)
    {
        title := (window != false) ? window : this.Title(&title)
        if !title
            return null
        ;// this block checks for the desktop or some common win explorer classes we want to ignore. You don't want the desktop trying to get fullscreened unless you want to replicate the classic windows xp lagscreen
        if (this.isProc(WinExist(title)) || (title = "Program Manager"))
            title := ""
        try {
            return WinGetMinMax(title,, "Editing Checklist -") ;a return value of 1 means it is maximised
        } catch {
            errorLog(UnsetError("Couldn't determine the active window or you're attempting to interact with an ahk GUI", -1),, 1)
            block.Off()
            return null
        }
    }

    /**
     * Attempts to determine the year of the current open adobe program
     * @param {String} progCheck is a passed in parameter containing the title of the current project
     * @param {String} which which program the user is attempting to find the name of. Must be either `AE` or `Premiere`
     * @returns {String} the YYYY of the currently open adobe program
     */
    __determineAdobeYear(progCheck, which, UserSettings) {
        try {
            ;// attempt to pull the year from the title
            if InStr(SubStr(progCheck, 1, 27), "(Beta)",, 1, 1) {
                return " (Beta)"
            }
            switch which {
                case "AE":       determineYear := SubStr(progCheck, InStr(SubStr(progCheck, 1, 25), SubStr(A_YYYY, 1, 2),, 1, 1), 4)
                case "Premiere": determineYear := ""
            }
        } catch {
            ;// fallback to `ptf {`
            switch which {
                case "AE":       determineYear := SubStr(A_YYYY, 1, 2) ptf.AEYearVer
                case "Premiere": determineYear := SubStr(A_YYYY, 1, 2) ptf.PremYearVer
            }
        }
        return determineYear
    }

    /**
     * Attempts to determine the title of the current open adobe program
     * @param {String} which which program the user is attempting to find the name of. Must be either `AE` or `Premiere`
     * @returns {String} the title of the currently open adobe program
     */
    __determineAdobeTitle(which) {
        if (progCheck := WinGetTitle(editors.%which%.class)) = ""
            progCheck := WinGetTitle(editors.%which%.winTitle)
        return progCheck
    }

    /**
     * This function is to reduce repeat code for the adobe name functions below.
     * @param {String} which is defining whether after effects or premiere should be checked
     * @param {VarRef} progCheck
     * @param {VarRef} titleCheck
     * @param {VarRef} saveCheck
     * @param {Boolean} [ttips=true]
     */
    __AdobeName(which, &progCheck?, &titleCheck?, &saveCheck?, ttips := true, UserSettings := "") {
        if (which != "AE" && which != "Premiere") {
            ;// throw
            errorLog(ValueError("Incorrect Parameter (#1) Passed to function", -1, which), "Parameter must be 'AE' or 'Premiere'",, 1)
        }
        try {
            __getClass(which) {
                return ((which = "Premiere") ? prem.class : AE.class)
            }
            if !WinExist(editors.%which%.winTitle) && !WinExist(__getClass(which))
                return {winTitle: false, titleCheck: null, saveCheck: null}
            progCheck := this.__determineAdobeTitle(which)
            adobeYear := this.__determineAdobeYear(progCheck, which, UserSettings)
            switch which {
                ;// we add the " -" to accomodate a window that is literally just called "Adobe -- [Year]"
                case "AE":       title := "Adobe After Effects " adobeYear " -"
                case "Premiere": title := editors.__determinePremName() adobeYear " -"
            }
            titleCheck := InStr(progCheck, title)
            saveCheck := (SubStr(progCheck, -1, 1) = "*") ? true : false
            ; MsgBox(progCheck "`n" adobeYear "`n" title "`n" titleCheck "`n" saveCheck)
            return {winTitle: progCheck, titleCheck: titleCheck, saveCheck: saveCheck}
        } catch as e {
            block.Off()
            if ttips = true
                tool.Cust("Couldn't determine the titles of Adobe programs")
            errorLog(e)
            return {winTitle: false, titleCheck: null, saveCheck: null}
        }
    }

    /**
     * This function will grab the title of premiere if it exists and check to see if a save is necessary
     * @param {VarRef} premCheck is the complete title of premiere
     * @param {VarRef} titleCheck is checking to see if the premiere window is available to save based off what's found in the current title. Will return `null` if premiere cannot be found or a boolean false if unavailable to save. Otherwise it will contain a number greater than or equal to 0
     * @param {VarRef} saveCheck is checking for an * in the title to say a save is necessary. Will return `null` if premiere cannot be found or a boolean false if save is not required. Otherwise it will return boolean true
     * @param {Boolean} [ttips=true] determine whether tooltips will display in the event that the title cannot be determined
     * @returns {Object | Boolean | null}
     * ```
     * ;// if Premiere isn't open `winget.PremName()` will return 0/false
     * prem := winget.PremName()
     * prem.winTitle        ;// is the current title of the open premiere window
     * prem.titleCheck      ;// a boolean value of if the window is available to save
     * prem.saveCheck       ;// a boolean value of if a save is currently necessary
     * ```
     */
    static PremName(&premCheck?, &titleCheck?, &saveCheck?, ttips := true) {
        premiere := this().__AdobeName("Premiere", &premCheck?, &titleCheck?, &saveCheck?, ttips, this.UserSettings)
        if !premiere.winTitle
            return false
        return {winTitle: premiere.winTitle, titleCheck: premiere.titleCheck, saveCheck: premiere.saveCheck}
    }

    /**
     * This function will grab the title of after effects if it exists and check to see if a save is necessary
     * @param {VarRef} aeCheck is the complete title of after effects
     * @param {VarRef} titleCheck is checking to see if the after effects window is available to save based off what's found in the current title. Will return unset if after effects cannot be found or a boolean false if unavailable to save. Otherwise it will contain a number greater than 0
     * @param {VarRef} saveCheck is checking for an * in the title to say a save is necessary.  Will return unset if after effects cannot be found or a boolean false if save is not required. Otherwise it will return boolean true
     * @returns {Object/Boolean}
     * ```
     * ;// if AE isn't open `winget.AE()` will return 0/false
     * ae := winget.AEName()
     * ae.winTitle        ;// is the current title of the open ae window
     * ae.titleCheck      ;// a boolean value of if the window is available to save
     * ae.saveCheck       ;// a boolean value of if a save is currently necessary
     * ```
     */
    static AEName(&aeCheck?, &titleCheck?, &saveCheck?, ttips := true) {
        ae := this().__AdobeName("AE", &aeCheck?, &titleCheck?, &saveCheck?, ttips)
        if !ae.winTitle
            return false
        return {winTitle: ae.winTitle, titleCheck: (IsSet(titleCheck) ? ae.titleCheck : unset), saveCheck: (IsSet(saveCheck) ? ae.saveCheck : unset)}
    }

    /**
     * This function is designed to retrieve the name of the client using some string manipulation of the dir path within Premiere's title. It uses `ptf.comms` as the "root" dir and expects the next folder in the path to be the client name.
     * @returns {String} The clients name
     */
    static ProjClient()
    {
        ;// if the user doesn't have either editors active
        if !WinExist(editors.Premiere.winTitle) && !WinExist(editors.AE.winTitle) {
                errorLog(TargetError("Couldn't determine an editor window", -1),, 1)
                return false
            }
        ;// attempt to grab title
        if !this.PremName(&premCheck) && !this.AEName(&aeCheck) {
            errorLog(TargetError("Unable to determine the client as the title is unable to be obtained", -1),, 1)
            return false
        }
        path := IsSet(premCheck) ? obj.SplitPath(premCheck) : obj.SplitPath(aeCheck)
        ;// if the comms folder isn't in the title path
        if !InStr(path.dir, ptf.comms) {
            errorLog(UnsetError("``ptf.comms`` folder not found in Premiere title", -1, path.dir),, 1)
            return false
        }
        return ClientName := SubStr(
            premCheck,                                                      ;// string
            start := (InStr(premCheck, ptf.comms) + StrLen(ptf.comms) + 1), ;// starting pos
            InStr(premCheck, "\",, start, 1) - start                        ;// length
        )
    }

    /**
     * A function to recover the path within the title of either `Premiere Pro` or `After Effects`.
     *
     * ## Warning
     *
     * Do not attempt to use `PremiereRemote` in this function. In the event that Premiere is hanging (say for example you've pushed a clip to ae but haven't saved the project somewhere yet) this function will also hang and never conclude.
     * @returns {Object}
     * ```
     * ;// "E:\comms\tomshi\video\project.prproj"
     * projPath := winget.ProjPath()
     * projPath.Path       ; E:\comms\tomshi\video\project.prproj
     * projPath.Name       ; project.prproj
     * projPath.Dir        ; E:\comms\tomshi\video
     * projPath.Ext        ; proj
     * projPath.NameNoExt  ; project
     * projPath.Drive      ; E:
     * ```
     */
    static ProjPath()
    {
        if !WinExist(Editors.Premiere.winTitle) && !WinExist(Editors.AE.winTitle)
            return false
        ;// attempt to get the editors name
        try {
            if WinExist(Editors.Premiere.winTitle)
                WinGet.PremName(&Name, &titlecheck)
            else if WinExist(Editors.AE.winTitle)
                WinGet.AEName(&Name, &titlecheck)
        }
        ;// if the name returns blank
        if !IsSet(titlecheck) || (!titlecheck || titlecheck = null) {
            tool.Cust("You're on a part of an Editor that won't contain the project path", 2000)
            return false
        }
        ;// string manipulation to get the path
        ;// getting the path
        entirePath := SubStr(name							;// string
            , dashLocation := InStr(Name, "-") + 2			;// start location
            , StrLen(Name) - dashLocation)                  ;// length
        ;// splitting the path
        path := obj.SplitPath(entirePath)
        ;// return object
        return {Path: entirePath, Name: path.Name, Dir: path.Dir, Ext: path.Ext, NameNoExt: path.NameNoExt, Drive: path.Drive}
    }

    /**
     * This function will grab the proccess ID of the current active window
     * @returns {Integer} Returns PID of the desired window
     */
    static PID(winTitle := "A", winText?, excludeTitle?, excludeText?)
    {
        try {
            return WinGetPID(winTitle, winText, excludeText, excludeText)
        } catch {
            errorLog(TargetError("Couldn't grab information about the active window", -1))
            return false
        }
    }

    /**
     * A function to return the size of a path in `bytes` by default.
     * @link Code from: `DepthTrawler` : https://discord.com/channels/115993023636176902/734109033832906874/1053085736196382771 (ahk discord)
     * @param {String} path is the filepath you wish to check
     * @param {Integer} option decides if you wish for the return value to be something other than `bytes`.
     *
     * `1`: returns `MB`
     *
     * `2`: returns `GB`
     *
     * `3`: returns `TB`
     * @returns {Integer} the filesize in `bytes` by default or in the option selected
     */
    static FolderSize(path, option?) {
        if !IsSet(option)
            return ComObject("Scripting.FileSystemObject").GetFolder(path).Size
        if option > 3 || option < 1 || !IsInteger(option) {
                ;// throw
                errorLog(ValueError("Parameter #2 invalid - Value Out of Range or Not an Integer", -1, option),,, 1)
            }
        ;// you convert bytes to another unit by x / (1024^y)
        ;// ie. bytes => MB ; x / (1024x1024x1024) OR x / 1024^2
        return (ComObject("Scripting.FileSystemObject").GetFolder(path).Size)/(1024**(option+1))
    }

    /**
     * This function checks the desired window to see if it is `ahk_exe explorer.exe` **&&** has a class name that correlates with a known classname specified in a map contained within `WinGet` (`explorerIgnoreMap`)
     * @param {Integer/String} hwnd the hwnd (or window parameter) of the window you wish to check. This value gets passed into `WinGetProcessName()` & `WinGetClass()` Defaults to the active window.
     * @returns {Boolean} returns `true` if the window is one contained within the Map, else returns `false`
     */
    static isProc(hwnd := "A") {
        ;// get processname/class of the first window in the list
        try {
            proc  := WinGetProcessName(hwnd)
            class := WinGetClass(hwnd)
        } catch {
            return false
        }
        ;// check to see if it's a win explorer process identified in a map within this class
        if (proc = "explorer.exe" && this.explorerIgnoreMap.Has(class)) || (proc = "AutoHotkey64.exe" && this.ahkIgnoreMap.Has(class)) || this.explorerIgnoreExeMap.Has(proc) || this.otherIgnoreMap.Has(class)
            return true
        return false
    }

    /**
     * Returns a fully qualified path
     * @link https://www.autohotkey.com/boards/viewtopic.php?t=120582&p=535232
     * @author SKAN
     * @param {String} path the path to your desired file/path
     * @returns {String} the path
     */
    static pathU(path) {
        OutFile := Format("{:260}", "")
        DllCall("Kernel32\GetFullPathNameW", "str", path, "uint",260, "str", OutFile, "ptr", 0)
        ; DllCall("Shell32\PathYetAnotherMakeUniqueName", "str", OutFile, "str", OutFile, "ptr", 0, "ptr", 0)
        return OutFile
    }

    /**
	 * Probes whether the window's UI thread is actually pumping messages right now by sending it a `WM_NULL` message with a timeout (`SMTO_ABORTIFHUNG`).
	 * @param {Integer} hwnd
	 * @param {Integer} [timeout=100] ms to wait for a reply
	 * @returns {Boolean} `true` if the window answered within `timeout`
	 */
    static isResponsive(hwnd, timeout := 100) {
        return DllCall("User32\SendMessageTimeoutW", "Ptr", hwnd, "UInt", 0, "Ptr", 0, "Ptr", 0
            , "UInt", 0x2, "UInt", timeout, "Ptr*", &r := 0)  ; SMTO_ABORTIFHUNG
    }

    /**
	 * Windows' own "not responding" detection. Only trips after ~5s of no message pumping, but returns instantly and never blocks
	 * @param {Integer} hwnd
	 * @returns {Boolean} `true` if windows considers the window hung
	 */
    static isHung(hwnd) => DllCall("User32\IsHungAppWindow", "Ptr", hwnd)

    /**
     * Combined check of `isHung()` and `isResponsive()`. Cheap non-blocking hung check first, then the responsiveness probe.
     * @param {Integer} hwnd
     * @param {Integer} [timeout=100] ms the responsiveness probe is allowed to wait
     * @returns {Boolean} `true` if window is hung, gone, or too busy to answer
     */
    static isBusy(hwnd, timeout := 100) {
        if !hwnd || !WinExist(hwnd)
            return true
        if this.isHung(hwnd)
            return true
        return !this.isResponsive(hwnd, timeout)
    }

    /**
     * Blocks until window answers again, `maxWait` passes, or (optionally) the user lets go of `keyName`
     * @param {Integer} hwnd
     * @param {Integer} [maxWait=15000] ms
     * @param {String} [keyName] if set, gives up as soon as this key is no longer physically held
     * @returns {Boolean} `true` if window became responsive, `false` if we gave up
     */
    static waitUntilResponsive(hwnd, maxWait := 15000, keyName?) {
        ;// no window to wait for - don't burn the whole timeout
        if !hwnd || !WinExist(hwnd)
            return false
        start := A_TickCount
        while this.isBusy(hwnd, 250) {
            if IsSet(keyName) && !GetKeyState(keyName, "P")
                return false
            if (A_TickCount - start) > maxWait
                return false
            Sleep 50
        }
        return true
    }

    /**
     * Determines if a bluetooth device is currently connected. This function uses `PowerShell` to read the `DEVPKEY_Device_IsConnected` property of any bluetooth device whose name matches.
     * > ### Note
     * > Calling `PowerShell` is slow (roughly `0.5-1s` per call). If you wish to poll for connection changes, keep your timer interval reasonable.
     * @returns {Boolean}
     */
    static isBluetoothConnected(deviceName) {
        ps := "Get-PnpDevice -Class Bluetooth | Where-Object { $_.FriendlyName -like '*" deviceName "*' } | "
            . "ForEach-Object { (Get-PnpDeviceProperty -InstanceId $_.InstanceId "
            . "-KeyName '{83DA6326-97A6-4088-9453-A1923F573B29} 15').Data }"
        output := cmd.result('powershell.exe -c "' ps '"')
        return InStr(output, "True") > 0
    }
}