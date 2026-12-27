/************************************************************************
 * @author tomshi
 * @date 2026/12/25
 * @version 3.0.4
 * @ai_disclosure this script is ai assisted. GUI development really isn't my strong suit, or what I enjoy doing - and the intricacies of lower level windows api's/dlls are way outisde my knowledge base. As a result this script has only exponentially improved since getting assistance. Pull requests to unslop are always welcome.
 ***********************************************************************/
; { \\ #Includes
#Include '%A_Appdata%\tomshi\lib'
#Include Classes\Settings.ahk
#Include GUIs\tomshiBasic.ahk
#Include GUIs\settingsGUI\editValues.ahk
#Include Classes\dark.ahk
#Include Classes\tool.ahk
#Include Classes\ptf.ahk
#Include Classes\obj.ahk
#Include Classes\WM.ahk
#Include Classes\reset.ahk
#Include Classes\winget.ahk
#Include Classes\CLSID_Objs.ahk
#Include Classes\notifyExt.ahk
#Include Other\Notify\Notify.ahk
#Include Other\Array.ahk
#Include Other\AxAHK\lib\AxGui.ahk
#Include Functions\refreshWin.ahk
#Include Functions\detect.ahk
#Include Functions\checkInternet.ahk
#Include Functions\generateAdobeShortcut.ahk
;}

/**
 * A GUI window to allow the user to toggle settings contained within the `settings.ini` file
 *
 * This window is built with `AxAHK` (https://github.com/owhs/axahk). \
 * Every change is written to `settings.ini` the moment it is made.
*/
settingsGUI()
{
    ;this function is needed to reload some scripts
    detect()
    ;// stop script from opening if the notify window still exists to give it a chance to save previous changes
    if Notify.Exist('settingsGUI') {
        loop 80 {
            if !Notify.Exist('settingsGUI')
                break
            sleep 25
        }
    }

    readSet := FileRead(ptf.lib "\GUIs\settingsGUI\values.json")
    setJSON := JSON.parse(readSet,, false)
    UserSettings := CLSID_Objs.load("UserSettings")

    try { ;attempting to grab window information on the active window for the `Add game` fields on the `Scripts` page
        winProcc := WinGetProcessName("A")
        winTitle := WinGet.Title()
    } catch {
        winProcc := ""
        winTitle := ""
    }

    darkMode := UserSettings.dark_mode
    version  := UserSettings.version
    mainTitle := "Settings " version
    if WinExist(mainTitle)
        return

    workDir := FileRead(A_AppData "\tomshi\installDir")

    g := AxGui({
        Title: mainTitle,
        Icon: ptf.rootDir "\Support Files\Icons\core func.ico",  ;// title bar icon
        Width: 920, Height: 700,
        MinWidth: 780, MinHeight: 560,
        Theme: (darkMode = true) ? "dark" : "light",
        MaximizeBox: false,
        EscapeCloses: true,
        ExitOnClose: false, ;// this is a function inside a running script, closing it must NOT end the script
        AutoRestart: false, ;// see the note about `tools\RegisterBrowserEmulation.ahk` in the AxAHK readme
        ;// row descriptions are one line with an ellipsis by default - let them wrap & keep the newlines from `values.json`
        ;// `.sref` is the styling for script/function names within descriptions (see `highlight()`)
        Css: ".card-row .desc { white-space: pre-line; overflow: visible; text-overflow: clip; }"
           . " .card-row .desc .sref { font-family: Consolas, monospace; font-weight: 700; color: #6cb8ff; }"
           . " body.theme-light .card-row .desc .sref { color: #005a9e; }"
    })

    ;----------------------------------------------------------------------------------------------------------------------------------
    ;//! MENU BAR & STATUS BAR
    /* g.AddMenuBar([
        {Title: "&File", Items: [
            ["&Add game to gameCheck.ahk…", (*) => g.ShowPage("scripts")],
            "-",
            ["&Close", closeAnd.Bind("")]
        ]},
        {Title: "&Open", Items: [
            ["&settings.ini", menu_Openini],
            ["&Settings Cheat Sheet", openWiki.Bind("cheat")],
            ["&Wiki Dir", openWiki.Bind("local")],
            ["&Wiki Web", openWiki.Bind("web")]
        ]}
    ]) */
    g.AddStatusBar([
        {Id: "dir",   Text: "Current working dir: " workDir, Icon: "E838", Grow: true, Tip: "Open the working directory", Click: openDir},
        {Id: "state", Text: "Scripts " (A_IsSuspended = 0 ? "Active" : "Suspended"), Icon: "E930", Width: 150}
    ])

    ;----------------------------------------------------------------------------------------------------------------------------------
    ;//! PAGE: GENERAL
    g.AddPage("general", "General", "E713")

    heading("Appearance")
    ;// dark mode toggle - the only setting that can also be `disabled` (OS too old)
    darkState := (darkMode = "disabled") ? "stop" : (isOn(darkMode) ? "true" : "false")
    g.AddRow("vrow_dark_mode Icon=E706", jTitle("dark"), jTip("dark", darkState))
    darkSw := g.AddSwitch("vdark_mode" (isOn(darkMode) ? " Checked" : ""))
    g.Use()
    darkSw.OnChange(darkToggled)
    if darkMode = "disabled"
        setEnabled(darkSw, false)

    heading("Startup")
    addToggle("run_at_startup",          "startup",                 "E7E8",, startupToggled)
    addToggle("show_adobe_vers_startup", "show_adobe_vers_startup", "E946")

    heading("Adobe")
    addToggle("adobeExeOverride", "adobeExeOverride", "E713")

    heading("Discord")
    addToggle("disc_disable_autoreply", "discAutoReply", "E8BD")

    ;----------------------------------------------------------------------------------------------------------------------------------
    ;//! PAGE: UPDATES
    g.AddPage("updates", "Updates", "E895")

    heading("Script updates")
    ;// update check - three states (`true`, `false` or `"stop"`)
    updState := UserSettings.update_check
    updKey   := (updState = "stop") ? "stop" : (isOn(updState) ? "true" : "false")
    g.AddRow("vrow_update_check Icon=E895", jTitle("updateCheck"), jTip("updateCheck", updKey))
    g.AddSegmented("vupdate_check Choose" ((updKey = "true") ? 1 : (updKey = "false") ? 2 : 3), "true:On|false:Silent|stop:Off")
        .OnChange(updateChanged)
    g.Use()

    ;// check for PreReleases
    betaStopped := (updKey = "stop")
    betaOn := !betaStopped && isOn(UserSettings.beta_update_check)
    g.AddRow("vrow_beta_update_check Icon=E7BA", "Check for Pre-Releases", "Also look for pre-release versions (requires update checks to be on)")
    betaSw := g.AddSwitch("vbeta_update_check" (betaOn ? " Checked" : ""))
    g.Use()
    betaSw.OnChange(betaChanged)
    if betaStopped
        setEnabled(betaSw, false)

    heading("Other update checks")
    addToggle("ahk_update_check",     "ahkUpdate",     "E895")
    addToggle("lib_update_check",     "libUpdate",     "E895")
    addToggle("package_update_check", "packageUpdate", "E895")
    addToggle("update_adobe_vers",    "versUpdate",    "E895")
    addToggle("update_git",           "gitUpdate",     "E895")

    ;----------------------------------------------------------------------------------------------------------------------------------
    ;//! PAGE: SCRIPTS
    ;// the number rows are generated from `editValues.ahk`
    numberVals := Map()
    for name, val in set_Edit_Val.OwnProps() {
        if IsObject(val) && val.HasOwnProp("control")
            numberVals[val.control] := val
    }

    g.AddPage("scripts", "Scripts", "E756")

    heading("autosave.ahk")
    addToggle("autosave_ae_bg_save",         "autosaveAeBgSave",         "E74E", "autosave")
    addToggle("autosave_always_save",        "autosaveAlwaysSave",       "E74E", "autosave")
    addToggle("autosave_beep",               "autosaveBeep",             "E74E", "autosave")
    addToggle("autosave_check_mouse",        "autosaveMouse",            "E74E", "autosave")
    addToggle("autosave_restart_playback",   "autosaveRestartPlayback",  "E74E", "autosave")
    addToggle("autosave_save_override",      "autosaveOverride",         "E74E", "autosave")
    addNumber(numberVals["autoSave"], "E916")

    heading("checklist.ahk")
    addToggle("checklist_hotkeys", "checklistHotkeys", "E762",, checklistNote)
    addToggle("checklist_tooltip", "checklistTooltip", "E762",, checklistNote)

    heading("Timers & limits")
    addNumber(numberVals["adobeTemp"],  "E74D")
    addNumber(numberVals["adobeFS"],    "E916")
    addNumber(numberVals["gameCheck"],  "E916")
    addNumber(numberVals["MIC"],        "E916")

    heading("Add game to gameCheck.ahk")
    g.AddText("Fill Caption", "Format: GameTitle ahk_exe game.exe  (eg. Minecraft ahk_exe javaw.exe).`nTry to remove anything from the title that is likely to change, such as version numbers. The fields are filled in from the window that was active before this one opened - if they're wrong, enter the correct info (WindowSpy, which comes with AHK, can find it).")
    g.AddRow("Icon=E7FC", "Game Title", "The (stable part of the) window title")
    gameTitleBox := g.AddEdit("vgameTitle w340", winTitle)
    g.Use()
    g.AddRow("Icon=E756", "Process Name", "The window's process")
    gameProcBox := g.AddEdit("vgameProcess w340", "ahk_exe " winProcc)
    g.Use()
    g.AddRow("Icon=E710", "Add to gameCheck.ahk", "Appends the game to your Game List")
    g.AddButton("Accent w110", "Add").OnEvent("Click", addGame)
    g.Use()

    thioSection()

    ;----------------------------------------------------------------------------------------------------------------------------------
    ;//! PAGES: PREMIERE & AFTER EFFECTS
    adobePage("Premiere")
    adobePage("AE")

    ;----------------------------------------------------------------------------------------------------------------------------------
    ;//! SIDEBAR BUTTONS: Reload / Hard Reset / Close (pinned to the bottom of the rail)
    ;// these are nav items without a `data-page`, so the rail leaves their clicks alone. `.nav-gap` pushes them to the bottom
    g.OnReady(addSidebarButtons)

    ;----------------------------------------------------------------------------------------------------------------------------------
    g.OnReady(highlightAll)
    g.OnClose(onClose)
    try DllCall("shell32\SetCurrentProcessExplicitAppUserModelID", "WStr", "Tomshiii.SettingsGUI")
    g.Show()
    ; g.AlwaysOnTop(true)
    SetTimer(statecheck, 1000)


    ;==================================================================================================================================
    ;//! HELPERS
    ;==================================================================================================================================

    /** strips the backticks (used for emphasis in `values.json` & `editValues.ahk`) and trims */
    clean(text) => Trim(StrReplace(text, "``", ""))

    /** `settings.ini` stores `true`/`false` as real booleans (and sometimes `"disabled"` or `"stop"`), this returns whether it is `true` */
    isOn(val) => (val = 1 || val = "true")

    /** the title of a setting from `values.json` */
    jTitle(key) {
        try return clean(setJSON.%key%.title)
        return key
    }

    /**
     * the description of a setting from `values.json`
     * @param {String} key the `values.json` key
     * @param {String} state `"true"`, `"false"` or `"stop"`
     */
    jTip(key, state) {
        try return clean(setJSON.%key%.tooltip.%state%)
        return ""
    }

    /** a small heading that sits above a group of rows */
    heading(text) => g.AddText('Fill Style="font-weight:600;margin:14px 0 2px;"', text)

    /** changes the second line of a setting row (needs the window to exist) */
    setDesc(rowID, text) {
        try {
            el := g.El(rowID).querySelector(".desc")
            el.innerText := text
            highlight(el)
        }
    }

    /** wraps every script (`name.ahk`) & function (`name()`) mentioned within an element in a styled `<span>` */
    highlight(el) {
        ;// script names that contain spaces have to be listed explicitly. `\x60` is a backtick
        static needle := "\x60?((?:adobe fullscreen check|Multi-Instance Close)\.ahk|[\w-]+\.ahk\b|\b[A-Za-z_]\w*(?:\.\w+)*\([^()<>]*\))\x60?"
        el.innerHTML := RegExReplace(el.innerHTML, needle, '<span class="sref">$1</span>')
    }

    /** styles the names in every row description once the page exists */
    highlightAll(*) {
        nodes := g.Doc.querySelectorAll(".card-row .desc")
        loop nodes.length
            highlight(nodes.item(A_Index - 1))
    }

    /** enables/disables a control. The library only restyles some controls, so the real element is disabled as well */
    setEnabled(ctl, on) {
        g.OnReady(apply)
        apply(*) {
            try ctl.Enabled := on
            try ctl._Input().disabled := !on
            try ctl.Style("opacity", on ? "1" : ".45")
        }
    }

    /** switches a switch from the script (the library doesn't update its On/Off label when it is set from code) */
    setSwitch(ctl, on) {
        ctl.Value := on ? 1 : 0
        try ctl.El.querySelector(".sw-label").innerText := on ? "On" : "Off"
    }

    /**
     * adds a setting row with a switch on the right
     * @param {String} ini the `settings.ini` key (with underscores)
     * @param {String} jsonKey the key in `values.json` that holds the title & descriptions
     * @param {String} icon a `Segoe Fluent Icons` code
     * @param {String} objName only used by the `autosave.ahk` settings, which are also sent to the running script
     * @param {Func} extra an optional function that is called with `(value, ctl)` after the setting is saved
     * @returns {Object} the switch
     */
    addToggle(ini, jsonKey, icon, objName := "", extra := "") {
        on := isOn(UserSettings.%ini%)
        rowID := "row_" ini
        g.AddRow("v" rowID " Icon=" icon, jTitle(jsonKey), jTip(jsonKey, on ? "true" : "false"))
        sw := g.AddSwitch("v" ini (on ? " Checked" : ""))
        g.Use()
        sw.OnChange(toggled.Bind(ini, jsonKey, objName, rowID, extra))
        return sw
    }

    /** the logic that every `addToggle()` switch shares */
    toggled(ini, jsonKey, objName, rowID, extra, ctl, value, *) {
        detect()
        UserSettings.%ini% := (value = 1) ? true : false
        setDesc(rowID, jTip(jsonKey, (value = 1) ? "true" : "false"))
        if (objName != "" && WinExist("autosave.ahk - AutoHotkey"))
            WM.Send_WM_COPYDATA(ini "," value "," objName, "autosave.ahk")
        if IsObject(extra)
            extra(value, ctl)
    }

    /**
     * adds a setting row with a number box on the right, generated from an entry in `editValues.ahk`
     * @param {Object} v one of the objects within `set_Edit_Val`
     * @param {String} icon a `Segoe Fluent Icons` code
     */
    addNumber(v, icon := "E916") {
        iniVar := StrReplace(v.iniInput, A_Space, "_")
        RegExMatch(v.UpDownOpt, "Range(-?\d+)-(\d+)", &range)
        unit := ""
        if RegExMatch(v.otherText, "\((GB|sec|min)\)", &u)
            unit := " " u[1]
        else if InStr(v.otherText, "ms")
            unit := " ms"
        g.AddRow("vrow_" v.control " Icon=" icon, clean(v.scriptText), clean(v.otherText))
        num := g.AddNumber("v" v.control " w120 Min=" range[1] " Max=" range[2] " Step=1" (unit != "" ? ' Suffix="' unit '"' : ""), UserSettings.%iniVar%)
        g.Use()
        num.OnChange(numberChanged.Bind(v.Bind, v.iniInput, v.objName, Integer(range[1]), Integer(range[2])))
    }

    /** the logic that every `addNumber()` box shares */
    numberChanged(script, ini, objName, lo, hi, ctl, value, *) {
        if !IsInteger(value)
            return
        value := Integer(value)
        if (value < lo || value > hi)
            return
        iniVar := StrReplace(ini, A_Space, "_")
        UserSettings.%iniVar% := value
        exists := winExt.ExistRegex(script " - AutoHotkey",,,, true)
        ignoreScripts := Mip("Multi-Instance Close.ahk", true, "gameCheck.ahk", true)
        if exists && script != "" && !ignoreScripts.Has(script) {
            WM.Send_WM_COPYDATA(iniVar "," value "," objName, script)
        }
    }


    ;==================================================================================================================================
    ;//! SETTING SPECIFIC LOGIC
    ;==================================================================================================================================

    darkToggled(ctl, value, *) {
        UserSettings.dark_mode := (value = 1) ? true : false
        setDesc("row_dark_mode", jTip("dark", (value = 1) ? "true" : "false"))
        ; g.Toast(jTip("dark", (value = 1) ? "true" : "false"), 3500)
        dark.menu(value = 1) ;// popup menus of the other (native) GUIs
        g.SetTheme((value = 1) ? "dark" : "light")
    }

    startupToggled(value, *) {
        if value = 1 {
            startupScript := ptf.rootDir "\PC Startup\Initialise.ahk"
            FileCreateShortcut(startupScript, ptf["scriptStartup"])
            return
        }
        if FileExist(ptf["scriptStartup"])
            FileDelete(ptf["scriptStartup"])
    }

    updateChanged(ctl, value, *) {
        switch value {
            case "true":  UserSettings.update_check := true
            case "false": UserSettings.update_check := false
            case "stop":  UserSettings.update_check := "stop"
        }
        setDesc("row_update_check", jTip("updateCheck", value))
        ;// pre-releases can't be checked for if updates aren't checked for at all
        stopped := (value = "stop")
        setSwitch(betaSw, !stopped && isOn(UserSettings.beta_update_check))
        setEnabled(betaSw, !stopped)
    }

    betaChanged(ctl, value, *) {
        UserSettings.beta_update_check := (value = 1) ? true : false
    }

    /** the checklist settings only apply once `checklist.ahk` has been restarted */
    checklistNote(*) {
        if WinExist("checklist.ahk - AutoHotkey")
            g.Alert("Please stop any active checklist timers and restart checklist.ahk for this change to take effect", "checklist.ahk")
    }


    /** appends the game from the `Scripts` page fields to `Game List.ahk` */
    addGame(*) {
        gameList := ptf["Game List"]
        if !FileExist(gameList) {
            g.Alert("Game List.ahk not found in the proper directory", "gameCheck")
            return
        }
        titleVal := Trim(gameTitleBox.Value)
        procVal  := Trim(gameProcBox.Value)
        if (titleVal = "" || procVal = "") {
            g.Alert("Both the game title and process name need to be filled in", "gameCheck")
            return
        }
        ;//! what to search for
        listFormat := Format('{} {}', titleVal, procVal)
        if InStr(FileRead(gameList), listFormat, 1,, 1) {
            g.Alert("The desired window is already in the list!", "Game already added!")
            return
        }
        ;// append input
        detect()
        FileAppend(",`n" listFormat, gameList)
        ;// reloading the script
        if WinExist("gameCheck.ahk - AutoHotkey")
            PostMessage 0x0111, 65303,,, "gameCheck.ahk - AutoHotkey"
        ;// checking if it worked
        if !InStr(FileRead(gameList), listFormat, 1,, 1) {
            g.Alert("Game added unsuccessfully :(", "gameCheck")
            return
        }
        g.Alert("Game added successfully!", "gameCheck")
    }


    ;==================================================================================================================================
    ;//! ADOBE PAGES
    ;==================================================================================================================================

    /** the folder that holds the `.json` files listing every supported adobe year/version */
    adobeJsonDir(short) {
        jsonFolder := ptf.SupportFiles "\Release Assets\Adobe SymVers\Vers\" short
        if !DirExist(jsonFolder "\") {
            ;// throw
            errorLog(ValueError("Adobe json directory cannot be found", -1, jsonFolder),,, 1)
        }
        return jsonFolder
    }

    /** returns an array of the supported years (newest first) */
    adobeYears(short) {
        jsonFolder := adobeJsonDir(short)
        supportedYears := []
        loop files jsonFolder "\*", "F" {
            supportedYears.Push(SubStr(A_Year, 1, 2) SubStr(A_LoopFileName, 2, 2))
        }
        supportedYears := supportedYears.Sort("C")
        return supportedYears.Reverse()
    }

    /** returns an array of the supported versions for that year (newest first) */
    adobeVers(short, year) {
        jsonFolder := adobeJsonDir(short)
        supportedVersMap := JSON.parse(FileRead(jsonFolder "\v" SubStr(year, 3, 2) ".json"))
        supportedVers := []
        for v in supportedVersMap
            supportedVers.Push(v)
        supportedVers := supportedVers.Sort("C")
        return supportedVers.Reverse()
    }

    /** we don't want the version ini value to change unless it's actually a new version number (not blank) */
    editAdobeVer(ini, val) {
        iniVar := StrReplace(ini, A_Space, "_")
        if InStr(val, "v") && InStr(val, ".")
            UserSettings.%iniVar% := val
    }

    /**
     * This function generates the Premiere Pro or After Effects settings page
     * @param {String} program either `"Premiere"` or `"AE"`
     */
    adobePage(program) {
        isPrem := (program = "Premiere")
        short := isPrem ? "prem" : "ae"
        adobeFullName := isPrem ? editors.__determinePremName() : "Adobe After Effects"
        shortcutName  := isPrem ? "Adobe Premiere Pro" : "Adobe After Effects"
        yearIniName   := short "_year"
        verIniName    := short "Ver"
        cacheIniName  := short "Cache"
        betaIniName   := short "IsBeta"
        iniInitYear   := UserSettings.%yearIniName%
        initVer       := UserSettings.%verIniName%
        syncing := false ;// true while the script itself is changing the version list

        years := adobeYears(short)
        yearIdx := 0
        try yearIdx := years.IndexOf(iniInitYear)
        if !yearIdx
            yearIdx := 1
        vers := []
        try vers := adobeVers(short, iniInitYear)
        verIdx := 0
        try verIdx := vers.IndexOf(initVer)
        if !verIdx
            verIdx := 1

        g.AddPage(short, isPrem ? "Premiere Pro" : "After Effects", isPrem ? "E714" : "E8B9")

        heading("Version")
        g.AddRow("vrow_" short "_year Icon=E787", "Year", "Changing the year refreshes the version list and regenerates your shortcuts")
        year := g.AddDDL("v" short "_year w120 Choose" yearIdx, years)
        g.Use()
        year.OnChange(yearChanged)

        g.AddRow("vrow_" short "_ver Icon=E8EF", "Version", "The version of " adobeFullName " the scripts should assume")
        ver := g.AddDDL("v" verIniName " w120 Choose" verIdx, vers)
        g.Use()
        ver.OnChange(verChanged)

        g.AddRow("vrow_" betaIniName " Icon=E7BA", "Is Beta Version?", "Changing this regenerates the " shortcutName " shortcut")
        g.AddSwitch("v" betaIniName (UserSettings.__convertToBool(betaIniName, "Adjust") = true ? " Checked" : ""))
            .OnChange(betaVersionChanged)
        g.Use()

        heading("Files")
        g.AddRow("vrow_" cacheIniName " Icon=E838", "Cache Dir", "Select the folder " adobeFullName " uses for its cache. (for ``startup.adobeTemp()``)")
        cache := g.AddEdit("v" cacheIniName " ReadOnly w300", UserSettings.%cacheIniName%)
        g.AddButton("x+8", "Select").OnEvent("Click", cacheSelect)
        g.Use()

        if isPrem {
            heading("Theme")
            themes := Map("Darkest", 1, "Dark", 2, "Light", 3)
            themeIdx := themes.Has(UserSettings.premDefaultTheme) ? themes[UserSettings.premDefaultTheme] : 1
            g.AddRow("vrow_premDefaultTheme Icon=E706", "Theme", "The fallback theme used when it can't be determined")
            g.AddDDL("vpremDefaultTheme w120 Choose" themeIdx, ["Darkest", "Dark", "Light"])
                .OnChange((ctl, value, *) => UserSettings.premDefaultTheme := value)
            g.Use()

            heading("PremiereRemote & UIA")
            addToggle("Remote_show_Icon",   "showRemoteicon", "E930")
            addToggle("Set_UIA_on_reload",  "UIAonReload",    "E713")

            heading("prem functions")
            addNumber(numberVals["delayPlaybackMS"],       "E916")
            addNumber(numberVals["toggleEnabledIgnore"], "E762")
            addNumber(numberVals["toggleEnabledOffset"], "E762")
        }

        ;// the year dropdown changed
        yearChanged(ctl, value, *) {
            newVers := []
            try newVers := adobeVers(short, value)
            syncing := true
            ver.SetOptions(newVers)
            if newVers.Has(1)
                ver.Value := newVers[1]
            syncing := false
            if !newVers.Has(1)
                return
            UserSettings.%yearIniName% := value
            title := "createShortcuts.ahk ahk_class AutoHotkey ahk_exe AutoHotkey64.exe"
            ignore := browser.vscode.winTitle
            if winExt.ExistRegex(title,, ignore,, true)
                winExt.WaitCloseRegex(title,,, ignore,, true)
            editAdobeVer(verIniName, newVers[1]) ;// call the func to reassign the settings values
            Run(ptf.Shortcuts "\createShortcuts.ahk false")
            WM.Send_WM_COPYDATA("regenKSA", "Core Functionality.ahk")
        }

        ;// the version dropdown changed (by the user)
        verChanged(ctl, value, *) {
            if syncing
                return
            UserSettings.%verIniName% := value
        }

        betaVersionChanged(ctl, value, *) {
            UserSettings.%betaIniName% := UserSettings.__convertToStr(value)
            generateAdobeShortcut(shortcutName, year.Value)
        }

        cacheSelect(*) {
            cur := UserSettings.%cacheIniName%
            slct := ""
            try slct := g.SelectFolder("Select " adobeFullName " Cache Folder", DirExist(cur) ? cur : "")
            if (slct = "")
                return
            UserSettings.%cacheIniName% := slct
            cache.Value := slct
        }
    }


    ;==================================================================================================================================
    ;//! THIO MBUTTON PAGE
    ;==================================================================================================================================

    /** This function generates the Thio MButton Script Settings (on the current page, which is `Scripts`) */
    thioSection() {
        heading("Thio MButton")

        addToggle("Use_Thio_MButton", "Use_Thio_MButton", "E765",, thioMaster)
        useMB   := addToggle("Use_MButton",      "Use_MButton",      "E765",, thioMButton)
        if !isOn(UserSettings.Use_Thio_MButton)
            setEnabled(useMB, false)

        g.AddRow("vrow_thioHotkey Icon=E765", "Activation hotkey", "The key that is used instead of MButton while `Use MButton` is off")
        hotkeyBox := g.AddEdit("vthioHotkey w150", UserSettings.alternate_MButton_Key)
        g.Use()
        hotkeyBox.OnEvent("KeyUp", (ctl, *) => UserSettings.alternate_MButton_Key := ctl.Value)
        hotkeyBox.OnEvent("Blur",  (ctl, *) => UserSettings.alternate_MButton_Key := ctl.Value)
        if isOn(UserSettings.Use_MButton)
            setEnabled(hotkeyBox, false)

        ;// `Use Thio MButton` was toggled
        thioMaster(value, *) {
            if value = 1 {
                UserSettings.Use_MButton := "false"
                setSwitch(useMB, false)
                setEnabled(useMB, true)
                setEnabled(hotkeyBox, true)
                return
            }
            UserSettings.Use_MButton := "disabled"
            setEnabled(useMB, false)
        }

        ;// `Use MButton` was toggled
        thioMButton(value, *) {
            setEnabled(hotkeyBox, value != 1)
        }
    }


    /** appends Reload / Hard Reset / Close to the bottom of the page rail */
    addSidebarButtons(*) {
        buttons := [["side_reload", "E72C", "Reload", "reload"],
                    ["side_hard",   "E777", "Hard Reset", "hard"],
                    ["side_close",  "E711", "Close", ""]]
        html := '<div class="nav-gap"></div>'
        for b in buttons
            html .= '<div class="nav-item" id="' b[1] '" data-tip="Settings are saved as you change them"><span class="ico">&#x' b[2] ';</span>' b[3] '</div>'
        g.Append("sidebar", html)
        for b in buttons
            g.On("click", b[1], closeAnd.Bind(b[4]))
    }

    ;==================================================================================================================================
    ;//! MENU BAR / STATUS BAR / CLOSING
    ;==================================================================================================================================

    openDir(*) {
        dirName := obj.SplitPath(workDir)
        if WinExist("ahk_exe explorer.exe " dirName.NameNoExt)
            WinActivate("ahk_exe explorer.exe " dirName.NameNoExt)
        else
            Run(workDir)
    }

    statecheck() {
        state := (A_IsSuspended = 0) ? "Active" : "Suspended"
        g.Status("state", "Scripts " state)
    }

    /** runs however the window gets closed */
    onClose(*) {
        SetTimer(statecheck, 0)
    }

    /**
     * Closes the settings window, then (optionally) reloads or resets the scripts
     * @param {String} which `"hard"` to hard reset, `"reload"` to reload, or leave blank to only close
     */
    closeAnd(which := "", *) {
        g.Close(true)
        switch which {
            case "hard":   reset.reset()
            case "reload": reset.ext_reload()
        }
    }
}