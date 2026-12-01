
; { \\ #Includes
#Include '%A_Appdata%\tomshi\lib'
#Include Classes\Editors\Premiere.ahk
#Include Classes\Editors\Premiere_UIA.ahk
#Include Classes\winget.ahk
#Include Classes\obj.ahk
#Include Classes\cursor.ahk
#Include Classes\block.ahk
; }

;// this was my old method to select all clips at the current playhead position
;// it required ahk to drag the mouse and manually select all relevant clips

premActive := WinActive(prem.winTitle) && !WinExist("ahk_class PLUGPLUG_UI_NATIVE_WINDOW_CLASS_NAME")
premTitle := WinGet.PremName()
checkType := (Type(premTitle) != "Object")
checkTitle := isObjHasProp(premTitle, "winTitle", false) && isObjHasProp(premTitle, "titleCheck", -1)
dialogueClass := prem.__checkDialogueClass()
coord.s()
origMouse := obj.MousePos()
checkCoords := prem.__checkCoords(origMouse)
if !premActive || (premActive && CaretGetPos(&x, &y)) || (premActive && !checkCoords) || (!premTitle || checkType || !checkTitle) || !dialogueClass {
    SendInput("d")
    errorLog(Error("cursor isn't within the timeline"))
    return
}
if !prem.__checkPremRemoteFunc(["custom/deselectAll", "custom/getPlayheadPosTicks", "custom/movePlayheadFrames"]) {
    errorLog(MethodError("Cannot determine PremiereRemote function", -1))
    return
}
timelineActive := premUIA_Values.__isPremPanelActive('timelineWindow')
if !timelineActive || timelineActive == null {
    errorLog(Error("timeline panel isn't active"))
    return
}
isClip := prem.isClipUnderCursor(origMouse, &colour1, &colour2)
if isClip == null || isClip == true {
    errorLog(Error("clip may be under the cursor"))
    return
}
KeyWait("d")
blocker := block_ext()
blocker.On()
try origTool := prem.getSelectedTool(, false)
try prem.selectTool("selectionTool",, true)
prem.__remoteUXP('custom/deselectAll')
t := prem.__remoteUXP('custom/getPlayheadPosTicks')
name := cursor.MatchCursor(cursor.GetCursorSignature(), cursor.premMap)
switch name {
    ; case "arrow":
    case "grab playhead":
        loop {
            prem.__remoteUXP("custom/movePlayheadFrames",, "frames=5")
            MouseMove(origMouse.x+1, origMouse.y, 0)
            MouseMove(origMouse.x, origMouse.y, 0)
        } until (cursor.MatchCursor(cursor.GetCursorSignature(), cursor.premMap) = "arrow")
    case "left trim", "left ripple", "right trim", "right ripple":
        blocker.Off()
        notifyExt.showIfNotExist('dHotkeyCursor',, "Move the cursor so no tools are shown.",,,, "DUR=4")
        return
    case "rolling edit":
        blocker.Off()
        notifyExt.showIfNotExist('dHotkeyRollEdit',, "what are you even doing...",,,, "DUR=4")
        return
}

if !prem.__getlayerMid(&midDivX, &midDivY) {
    errorLog(Error("failed to find the middle divider"))
    blocker.Off()
    return
}
aboveOrBelow := (origMouse.y < midDivY) ? true : false
drag := (aboveOrBelow = true) ? prem.timelineYControl : prem.timelineYValue+1

add := 1
loop 4 {
    SendInput("{LButton Down}")
    MouseMove(origMouse.x+add, drag, 0)
    sleep 16
    MouseMove(1, 0, 1, "R")
    SendInput("{LButton Up}")
    if prem.isClipSelected()
        break
    add += 2
}
if origTool != false && origTool !== null
    prem.selectTool(origTool,, true)
MouseMove(origMouse.x, origMouse.y, 0)
if IsSet(t)
    prem.__remoteUXP('custom/setPlayheadPosTicks',, "ticks=" t)
blocker.Off()
prem.__focusTimeline()