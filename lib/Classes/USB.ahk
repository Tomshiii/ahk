/************************************************************************
 * @description A collection of functions to interact with, and retrieve information from, USB devices.
 * @author tomshi
 * @date 2026/11/30
 * @version 1.0.0
 ***********************************************************************/

class USB {
    /**
     * Determine if a USB device is connected
     * @param {String} vidPid the VID/PID value of the desired device. e.g. "VID_046D&PID_C52B"
     * @returns {Boolean}
     */
    static isUSBConnected(vidPid) {
        wmi := ComObjGet("winmgmts:\\.\root\cimv2")
        for dev in wmi.ExecQuery("SELECT * FROM Win32_PnPEntity WHERE DeviceID LIKE '%" vidPid "%' AND Status = 'OK'")
            return true
        return false
    }

    /**
     * Polls COM and retrieves all connected USB devices
     * @returns {Map} {DeviceID, Name}
     */
    static getUSB() {
        wmi := ComObjGet("winmgmts:\\.\root\cimv2")
        list := Map()
        for dev in wmi.ExecQuery("SELECT * FROM Win32_PnPEntity WHERE DeviceID LIKE 'USB\\VID%'")
            list[dev.DeviceID] := dev.Name
        return list
    }

    /**
     * Stores the current USB devices, prompts the user to plug/unplug a device, then returns the difference. Useful for finding the `VID`/`PID` of a device that only shows a generic name.
     * @returns {String} a string with a line for every difference found, in the format `ADDED: name | deviceID` or `REMOVED: name | deviceID`. Returns an empty string if nothing changed.
     */
    static pollChanges() {
        before := this.getUSB()
        MsgBox("Unplug or plug in your device, then click OK")
        after := this.getUSB()

        out := ""
        for id, name in after
            if !before.Has(id)
                out .= "ADDED: " name " | " id "`n"
        for id, name in before
            if !after.Has(id)
                out .= "REMOVED: " name " | " id "`n"
        return out
    }
}