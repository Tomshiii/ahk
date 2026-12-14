; { \\ #Includes
#Include '%A_Appdata%\tomshi\lib'
#Include Classes\clip.ahk
#Include Other\UIA\UIA.ahk
; }

/**
 * Attempts to retrieve the currently selected text.\
 * Will attempt using `EditGetSelectedText` & `UIA` before falling back to sending a `Ctrl+c` keystroke and using the clipboard
 * @returns {String}
 */
getSelectedText() {
    attemptAHK := ahkGetSelectedText()
    attemptUIA := uiaGetSelectedText()
    if !attemptAHK && !attemptUIA
        return clipGetSelectedText()
    return (!attemptAHK ? attemptUIA : attemptAHK)
}

/** Determines the selected text using the clipboard */
clipGetSelectedText() {
    store := clip.clear()
    if !clip.copyWait(store.storedClip)
        return ""
    return A_Clipboard
}

/** Attempt to determine selected text using `EditGetSelectedText` */
ahkGetSelectedText() {
    try classNN := ControlGetClassNN(ControlGetFocus("A"))
    try win := WinGet.Title()
    if !IsSet(classNN) || !IsSet(classNN)
        return ""
    try return EditGetSelectedText(classNN, win)
    catch {
        return ""
    }
}

/** Attempt to determine selected text using UIA */
uiaGetSelectedText() {
    text := GetSelectedText()
    return (!text ? GetSelectedText2() : text)

    GetSelectedText() {
        try {
            el := UIA.GetFocusedElement()
            ; The focused element should expose TextPattern
            if el.IsTextPatternAvailable {
                ranges := el.TextPattern.GetSelection()   ; array of TextRange (can be multiple)
                out := ""
                for r in ranges
                    out .= r.GetText()
                return out
            }
        }
        return ""
    }
    GetSelectedText2() {
        try {
            el := UIA.GetFocusedElement()
            ; Try the focused element first, then search the window for any text-pattern element
            if !el.IsTextPatternAvailable
                el := UIA.ElementFromHandle(WinExist("A")).FindElement({IsTextPatternAvailable: true})
            for r in el.TextPattern.GetSelection()
                return r.GetText()
        }
        return ""
    }
}