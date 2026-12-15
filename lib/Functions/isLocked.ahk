/**
 * Determines if the system is locked
 * @returns {Boolean}
 */
isLocked() {
    try {
        if !DllCall("wtsapi32\WTSQuerySessionInformationW", "ptr", 0, "uint", 0xFFFFFFFF, "int", 25, "ptr*", &buf := 0, "uint*", &size := 0)
            return true
        locked := NumGet(buf, 16, "int") = 0 ; SessionFlags: 0 = locked
        DllCall("wtsapi32\WTSFreeMemory", "ptr", buf)
        return locked
    }
    return false
}