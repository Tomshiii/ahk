; { \\ #Includes
#Include '%A_Appdata%\tomshi\lib'
#Include Classes\constants.ahk
#Include Functions\getCCXVersion.ahk
; }

;// using this is dangerous, it can leave hidden versions of plugins installed.

full_command_line := DllCall("GetCommandLine", "str")
if not (A_IsAdmin or RegExMatch(full_command_line, " /restart(?!\S)"))
{
    try
    {
        if A_IsCompiled
            Run '*RunAs "' A_ScriptFullPath '" /restart'
        else
            Run '*RunAs "' A_AhkPath '" /restart "' A_ScriptFullPath '"'
    }
    ExitApp()
}

extensions := [
    ["PremiereRemote", "de.sebinside.premiereremote_"],
    ["AERemote",       "de.sebinside.aeremote_"]
]
for ext in extensions {
    loop files ptf.ProgCommon "\Adobe\UXP\Plugins\External\" ext[2] "*", "D" {
        try DirDelete(A_LoopFilePath, true)
        catch
            ExitApp(CONST.ErrorCode.PREMIEREREMOTE_DELETE_STALE_DIRS_FAIL)
    }
}
ExitApp(CONST.ErrorCode.GENERIC_PASS)