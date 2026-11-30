; { \\ #Includes
#Include '%A_Appdata%\tomshi\lib'
#Include Classes\notifyExt.ahk
#Include Classes\ptf.ahk
#Include Classes\cmd.ahk
; }

;// this script was mostly just messing around, I don't really have an intention on using it fulltime anywhere

dir := ptf.SupportFiles "\Mouse Stuff\"
SetTimer(__doCheck, 5)

global lastCheck := A_TickCount
__doCheck(*) {
    static notifyTag := 'E9Pro_Battery'
    static battNotify := unset
    global lastCheck

    out := cmd.result(Format('py -3.13 {1} {2}', "E9Pro_set.py", "battery"),,, dir)
    if !RegExMatch(Trim(out, " `r`n`t"), "^(\d+)%$", &m) {
        if Notify.Exist(notifyTag)
            Notify.Destroy(notifyTag)
        return
    }

    if Notify.Exist(notifyTag) && A_TickCount - lastCheck < 60000
        return
    lastCheck := A_TickCount
    batteryPercent := Integer(m[1])
    text := batteryPercent "%"
    if !Notify.Exist(notifyTag) {
        battNotify := Notify.Show(, text, 'C:\Windows\System32\mmcndmgr.dll|icon51',,, (batteryPercent > 20 ? 'bdr=Green' : 'bdr=Red') ' iw=20 pad=5,5,4,8,8,8,4,5 dgc=0 dga=1 dur=0 pos=BL show=Fade@250 hide=Fade@250 maxW=400 tag=' notifyTag)
    } else {
        Notify.DrawBorderRound(battNotify["hwnd"], batteryPercent <= 20 ? "Red" : "Green")
        battNotify["msg"].Text := text
    }
}