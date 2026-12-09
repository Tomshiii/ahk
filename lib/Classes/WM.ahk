/************************************************************************
 * @description A collection of WM scripts found scattered through the web/ahk docs
 * @author lexikos, tomshi
 * @date 2026/12/09
 * @version 1.3.15
 ***********************************************************************/

; { \\ #Includes
#Include "%A_Appdata%\tomshi\lib"
#Include Classes\tool.ahk
#Include Classes\Mip.ahk
#Include Classes\Editors\Premiere.ahk
#Include Functions\detect.ahk
; }

class WM {

    static timerScripts := Mip("autosave.ahk", "autosave", "adobe fullscreen check.ahk", "adobeCheck", "premKeyCheck", "keyCheck", "gameCheck.ahk", "gameCheck", "Multi-Instance Close.ahk", "multiRemoteStop", "determineUIA.ahk", "determineRemoteStop")

    static storeNotify := Map()

    /**
     * This is a function designed to allow tooltips to appear while hovering over certain GUI elements. Use the example listed below & `GuiCtrl.ToolTip := "desired tooltip"` to make this function work
     *
     * @link code can be found on the ahk website : https://lexikos.github.io/v2/docs/objects/Gui.htm#ExToolTip
     * ```
     * ;// This function needs to be called differenctly to other functions in this class
     * move := WM()
     * mv := ObjBindMethod(move, "On_WM_MOUSEMOVE")
     * OnMessage(0x0200, mv)
     *
     * ;// or the below as a one liner
     * OnMessage(0x0200, ObjBindMethod(WM(), "On_WM_MOUSEMOVE"))
     * ```
     */
    On_WM_MOUSEMOVE(wParam, lParam, msg, Hwnd) {
        ListLines(0)
        static PrevHwnd := 0
        if (Hwnd != PrevHwnd)
        {
            Text := "", ToolTip() ; Turn off any previous tooltip.
            CurrControl := GuiCtrlFromHwnd(Hwnd)
            if CurrControl
            {
                if !CurrControl.HasProp("ToolTip")
                    return ; No tooltip for this control.
                Text := CurrControl.ToolTip
                SetTimer () => ToolTip(Text), -1000
                SetTimer () => ToolTip(), -4000 ; Remove the tooltip.
            }
            PrevHwnd := Hwnd
        }
    }

    /**
     * Sends the specified string to the specified window and returns the reply.
     * The reply is 1 if the target window processed the message, or 0 if it ignored it.
     * @param {String} str is the string you wish to send
     * @param {String} scriptTitle the title of the script you wish to target. The passed string must be the entire filename (including the `.ahk` extension)
     * @param {Integer} [timeout=4000] time in `ms` you want the function to wait before timing out. A negative number will instantly time out
     * @param {Boolean} [doTooltips=true] determine whether you wish for a tooltip to be presented on timeout. Will also log any timeouts.
     * @return the response from the target window
     */
    static Send_WM_COPYDATA(str, scriptTitle, timeout := 4000, doTooltips := true) {
        CopyDataStruct := Buffer(3*A_PtrSize)  ; Set up the structure's memory area.
        ; First set the structure's cbData member to the size of the string, including its zero terminator:
        SizeInBytes := (StrLen(str) + 1) * 2
        NumPut( "Ptr", SizeInBytes  ; OS requires that this be done.
            , "Ptr", StrPtr(str)  ; Set lpData to point to the string itself.
            , CopyDataStruct, A_PtrSize)
        Critical()
        dct := detect()
        returnDct() => (DetectHiddenWindows(dct.windows), SetTitleMatchMode(dct.title))
        ; Must use SendMessage not PostMessage.
        try {
            RetValue := SendMessage(0x004A, 0, CopyDataStruct,, scriptTitle " ahk_class AutoHotkey",,,, timeout) ; 0x004A is WM_COPYDATA.
        } catch {
            if doTooltips {
                tool.Cust("SendMessage timed out: " scriptTitle)
                errorLog(TimeoutError("SendMessage timed out: " scriptTitle, -2))
            }
            returnDct()
            Critical("Off")
            return false
        }
        returnDct()
        Critical("Off")
        return RetValue  ; Return SendMessage's reply back to our caller.
    }

    /**
     * Recieves a custom string sent by `WM.Send_WM_COPYDATA()`
     * @param {} wParam
     * @param {} lParam
     * @param {} msg
     * @param {} hwnd
     * @return {String}
     * ```
     * OnMessage(0x004A, test)  ; 0x004A is WM_COPYDATA
     * test(wParam, lParam, msg, hwnd) {
     *    res := WM.Receive_WM_COPYDATA(wParam, lParam, msg, hwnd)
     *    MsgBox("smelly" res)
     * }
     * ```
     */
    static Receive_WM_COPYDATA(wParam, lParam, msg, hwnd) {
        StringAddress := NumGet(lParam, 2*A_PtrSize, "Ptr")  ; Retrieves the CopyDataStruct's lpData member.
        CopyOfData := StrGet(StringAddress)  ; Copy the string out of the structure.
        return CopyOfData
    }

    /**
     * This function is to help allow for scripts to pass messages to and from the main script
     */
    static __recieveMessage(wParam, lParam, msg, hwnd) {
        res := this.Receive_WM_COPYDATA(wParam, lParam, msg, hwnd)
        splitMsg := StrSplit(res, ",")
        /* switch splitMsg[1] {
            case :
                response :=
                this.Send_WM_COPYDATA(response, splitMsg[2])
        } */
    }

    /**
     * This function is to help allow for scripts to pass messages back and forth
     */
    static __parseMessageResponse(wParam, lParam, msg, hwnd) {
        res := this.Receive_WM_COPYDATA(wParam, lParam, msg, hwnd)
        backup := res
        res := StrSplit(res, ",")
        determineWhich := res[1]
        res.RemoveAt(1)
        switch determineWhich {
            case "adobe_FS", "autosave_MIN":          %res[2]%.__changeVar(res[1]*1000)
            case "autosave_stop", "adobe_fullscreen_check_stop",
            "gameCheck_stop", "premKeyCheck_stop":    %res[1]%.__remoteStop()
            case "Multi-Instance_Close_stop", "determineUIA_stop": %res[1]%.__remoteStop()
            case "autosave_beep":                     %res[2]%.beep := res[1]
            case "autosave_save_override":            %res[2]%.saveOverride := res[1]
            case "autosave_check_mouse":              %res[2]%.checkMouse := res[1]
            case "autosave_always_save":              %res[2]%.alwaysSave := res[1]
            case "autosave_restart_playback":         %res[2]%.restartPlayback := res[1]
            case "autosave_ae_bg_save":               %res[2]%.autosave_ae_bg_save := res[1]
            case "regenKSA":
                ;// causes `Core Functionality.ahk` to regen `KSA`
                ;// Fixes scripts throwing when reloaded due to `27.0+` pathing changes within the `.kys` files
                ;// only really necessary during the transition from versions <27.0 to >27.0
                Critical("On")
                try ObjRegisterActive(KSA, "")
                KSA := KeyShortAdjust()
                ObjRegisterActive(KSA, CLSID_Objs["KSA"])
                Critical("Off")
            case "NotifyDeleteIfExist":
                ;// facilitates the `minTime` logic
                tag := res[1], force := res[2] = 1, minTime := res[3]
                remaining := minTime - (A_TickCount - (this.storeNotify.Has(tag) ? this.storeNotify[tag] : 0))
                SetTimer(__destroy.Bind(tag, force), -Max(remaining, 1))
                return

                __destroy(tag, force) {
                    try notifyExt.destroyDupes(tag, force)
                    try Notify.Destroy(tag, force)
                }
            case "NotifyNotExist":
                paramSplit := StrSplit(SubStr(backup, StrLen("NotifyNotExist,")+1), "|||")
                tag      := paramSplit[1]
                title    := paramSplit[2]
                msgg     := paramSplit[3]
                image    := paramSplit[4]
                sound    := paramSplit[5]
                ; callback := paramSplit[6]
                options  := paramSplit[7]
                duration := RegExMatch(options, "i)dur=(\d+)", &match) ? match[1] : "8"
                duration := (duration = 0) ? "1" : duration

                if !Notify.Exist(tag) && !this.storeNotify.Has(tag) {
                    this.storeNotify.Set(tag, A_TickCount) ; value is now the time it was shown
                    checkObj := __checkFinished.Bind(tag)
                    callback := __callback.Bind(tag, checkObj)
                    showObj  := () => Notify.Show(title, msgg, image, sound, callback, options " tag=" tag)

                    SetTimer(showObj, -1)
                    SetTimer(checkObj, -(duration*1000))
                    ; WinWait("_" tag,, 1) ;// doing anything here causes audio not to play
                    return

                    __callback(tag, checkObj, *) {
                        notifyExt.destroyDupes(tag)
                        this.storeNotify.Delete(tag)
                        SetTimer(checkObj, 0)
                    }
                    __checkFinished(tag, *) {
                        notifyExt.destroyDupes(tag)
                        if !Notify.Exist(tag) {
                            this.storeNotify.Delete(tag)
                            SetTimer(, 0)
                            return
                        }
                        SetTimer(, -16)
                    }
                }

            default:
                MsgBox("A message attempt was made but a declaration for its contents hasn't been defined. This means that Tomshi has made a mistake somewhere. Please open an issue on github explaining how to reproduce this message to alert him of his mistake!`n`nFor debug purposes;`ndetermineWhich: " determineWhich)
        }
        Critical('Off')
    }
}