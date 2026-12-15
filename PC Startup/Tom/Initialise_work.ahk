#Warn VarUnset, StdOut
#Requires AutoHotkey v2.0
#Include '%A_Appdata%\tomshi\lib'
#Include *i Classes\CLSID_Objs.ahk
#Include *i Classes\winExt.ahk
#Include *i Functions\getLocalVer.ahk
#Include *i Functions\isReload.ahk
#Include *i Functions\isLocked.ahk

while isLocked()
    Sleep(1000)

;// let the system load briefly before initialising
if A_TickCount <= (60*1000)
    Sleep 5000

if !FileExist(A_Appdata "\tomshi\installDir")
    return
installDir := FileRead(A_Appdata "\tomshi\installDir")

hotkeylessTitle := "\\Core Functionality\.ahk ahk_class AutoHotkey ahk_exe AutoHotkey64.exe"
ignore := "ahk_exe Code.exe"
if exists := winExt.ExistRegex(hotkeylessTitle,, ignore,, true) {
    try ProcessClose(winExt.PIDRegex("ahk_id " exists,, ignore,, true))
}

try Run(installDir "\Core Functionality.ahk")
catch {
    if !isReload()
        Reload()
}
if !CLSID_Objs.waitCoreFuncs(15) {
    sleep 2000
    try CLSID_Objs.load("Loading")
    catch {
        throw TimeoutError("Core Functionality.ahk failed to load in time")
    }
}

;// set verson file
getVer := FileRead(ptf.SupportFiles "\ver_backup")
verFile := A_AppData "\tomshi\version"
if !FileExist(verFile) {
    FileAppend(getVer, verFile)
} else {
    currVer := FileRead(verFile)
    if VerCompare(getVer, currVer) > 0 {
        FileDelete(verFile)
        FileAppend(getVer, verFile)
    }
}

;// the rest
Run(installDir "\PC Startup\Tom\PC Startup_work.ahk")