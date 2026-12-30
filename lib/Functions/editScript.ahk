; { \\ #Includes
#Include '%A_Appdata%\tomshi\lib'
#Include Classes\ptf.ahk
; }

editScript(script, overrideEditor?) {
    ;// an editor passed in skips the registry lookup entirely
    if IsSet(overrideEditor) && overrideEditor != "" {
        editor := overrideEditor
    } else {
        ;// default of "" keeps a missing HKCR\AutoHotkeyScript from throwing
        editor := SubStr(origReg := RegRead("HKCR\AutoHotkeyScript\Shell\Edit\Command",, ""), 1, InStr(origReg, A_space '"%l"',, 1, 1))
    }
    if editor = "" {
        if !FileExist(A_ProgramFiles "\AutoHotkey\UX\ui-editor.ahk") {
            ;// throw
            errorLog(TargetError("Could not determine an editor nor find the AHK editor script", -1),,, true)
            return
        }
        Run(A_ProgramFiles "\AutoHotkey\UX\ui-editor.ahk")
        return
    }
    if InStr(editor, "Microsoft VS Code\Code.exe",, 1, 1) && !WinExist("ahk_exe Code.exe") {
        Run(editor)
        ToolTip("waiting for vscode to open")
        ;// a timeout stops this thread hanging forever if Code never opens; fall through
        ;// and try to open the script anyway
        if !WinWait("ahk_exe Code.exe",, 10)
            errorLog(TimeoutError("Waiting for vscode to open timed out", -1))
        ToolTip("")
        sleep 1000
        Run(editor A_Space Format('"{}"', script))
        return
    }
    Run(editor A_Space Format('"{}"', script))
    return
}