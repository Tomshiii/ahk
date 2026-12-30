/************************************************************************
 * @description
 * @author tomshi
 * @date 2026/12/30
 * @version 1.1.26
 ***********************************************************************/

; { \\ #Includes
#Include '%A_Appdata%\tomshi\lib'
#Include Other\ObjRegisterActive.ahk
#Include Other\createGUID.ahk
#Include Classes\Mip.ahk
#Include Classes\winExt.ahk
#Include Classes\errorLog.ahk
#Include Classes\notifyExt.ahk
#Include Other\Mutex.ahk
#Include Other\Notify\Notify.ahk
#Include Functions\detect.ahk
; }

class CLSID_Objs {
    static coreUnreachable := false

    ;// this shouldn't be `static __New()` -- otherwise apps like `multi-dl.ahk` will throw simply for having it included through other libs
    static checkCoreFunc() {
        if A_ScriptName = "Core Functionality.ahk"
            return
        if !winExt.ExistRegex("Core Functionality.ahk",,,, true) {
            if this.errorWinExist() = true {
                Notify.Show(, A_ScriptName " will close as Core Functionality.ahk is not opened.", 'C:\Windows\System32\shell32.dll|icon153',,, 'dur=4 bc=0x3E0000 bdr=Red show=Fade@250 hide=Fade@250 maxW=400')
                sleep 4000
                ExitApp()
            }
            else
                throw Error("Core Functionality.ahk isn't running.", -2)
        }
    }
    static generateCLSID() => CreateGUID()
    static errorWinExist() {
        list := WinGetList(".ahk ahk_class #32770")
        found := false
        for _, v in list {
            txt := WinGetText(v)
            if !InStr(txt, "Error: Core Functionality.ahk isn't running.")
                continue
            found := true
            break
        }
        return found
    }

    static __Item := Mip(
        "prem",            "{0A2B6915-DEEE-4BF4-ACF4-F1AF9CDC5468}",
        "ae",              "{1D5AA6FA-E1A5-45A2-B6FA-5D285FEF6700}",
        "ps",              "{FAD7D49E-6532-46D8-94E3-F1707DC9B34A}",
        "UserSettings",    "{AC89B835-1CD6-4CC3-AFCC-56360FD5116F}",
        "determineUIA",    "{6A7B49B5-8947-488D-ABDD-4BC7FFA60B12}",
        "KSA",             "{A6A98BC1-C523-4F2E-8CB9-839106A6C8E1}",
        "Loading",         "{DFEF77D2-D0BE-4F54-BAF8-D0B456F6D959}",
        "determineActive", "{FB43A603-D55E-4615-8558-2BF1644CD4EC}",
        "premSlots",       "{307A7C63-03F9-49D4-AE34-F8196809D22C}"
    )

    /**
     * Non-blocking-poll version of Mutex.Wait() that keeps the message queue pumping
     * (via Sleep) so this script can still service incoming COM calls while it waits.
     * @param {Mutex} mtx the mutex object to wait on
     * @param {Integer} timeout total time to wait, in ms
     * @param {Integer} pollInterval how often to re-check, in ms
     * @returns {Integer} WAIT_OBJECT_0 / WAIT_ABANDONED / WAIT_TIMEOUT / WAIT_FAILED
     */
    static pumpWait(mtx, timeout := 5000, pollInterval := 15) {
        startTime := A_TickCount
        loop {
            result := mtx.Wait(0)
            if (result != WAIT_TIMEOUT)
                return result
            if (A_TickCount - startTime >= timeout)
                return WAIT_TIMEOUT
            Sleep(pollInterval)
        }
    }

    /**
     * Checks `Core Functionality.ahk`'s event and waits for it to return true.
     * @param {Integer} [waitSec=2]
    */
    static waitCoreFuncs(waitSec := 2) {
        if A_IsAdmin && this.coreUnreachable
            return false
        deadline := A_TickCount + (waitSec * 1000)
        hEvt := 0
        while !(hEvt := DllCall("OpenEventW", "UInt", 0x00100000, "Int", false, "Str", "Global\CoreFunc_Ready", "Ptr")) {
            if A_TickCount >= deadline
                return false
            Sleep(16)
        }
        result := 0x102
        while A_TickCount < deadline {
            result := DllCall("WaitForSingleObject", "Ptr", hEvt, "UInt", 0)
            if result != 0x102
                break
            Sleep(15)
        }
        DllCall("CloseHandle", "Ptr", hEvt)
        if result != 0
            return false

        ;// event is set, but tolerate a brief ROT lag
        while A_TickCount < deadline {
            try loading := this.load("Loading", true, 100)
            catch
                loading := false
            if loading
                return true
            if this.coreUnreachable
                return false
            Sleep(16)
        }
        return false
    }

    /**
     * Safely load an object with mutex locking
     * @param {String} [clsid] the clsid of the desired object. if `inClass` is set to `false` this param must be the entire clsid string (including `{`/`}`). ie, `"{0A2B6915-DEEE-4BF4-ACF4-F1AF9CDC5468}"`
     * @param {Boolean} [inClass=true] determine whether to use a known clsid value from an internal map
     * @param {Integer} timeout milliseconds to wait for lock (default 5000)
     */
    static load(clsid, inClass := true, timeout := 5000) {
        this.checkCoreFunc()
        if inClass && !this.__Item.Has(clsid)
            throw ValueError("Unknown CLSID key: '" clsid "'", -1)
        objName := inClass ? "CoreFunc_" clsid : "custom_" clsid
        mtx := Mutex({Name: "Global\" objName})

        try {
            result := this.pumpWait(mtx, timeout)
            switch result {
                case WAIT_OBJECT_0, WAIT_ABANDONED:
                    try {
                        return ComObjActive(((inClass = true) ? CLSID_Objs[clsid] : clsid))
                    } catch OSError as e {
                        ;// MK_E_UNAVAILABLE: object isn't in the ROT yet (core script still loading)
                        if (e.Number & 0xFFFFFFFF) = 0x800401E3
                            return false
                        throw e
                    } catch as e {
                        ;// plain Error: this is what elevated scripts get when they can't see Core's ROT entries
                        if A_IsAdmin && InStr(e.Message, "0x800401E3")
                            CLSID_Objs.coreUnreachable := true
                        throw e
                    } finally {
                        mtx.Release()
                        notifyExt.destroyDupes("mutexLock_" clsid)
                    }
                case WAIT_TIMEOUT:
                    notifyExt.showIfNotExist("mutexLock_" clsid,, 'Timeout waiting for lock on: ' objName, 'icon!', 'Speech Off',, 'dur=6 bdr=Yellow maxW=400')
                    errorLog(TimeoutError('Timeout waiting for lock on: ' objName, -2))
                    sleep 250
                    return false
                case WAIT_FAILED:
                    errorLog(TimeoutError('Failed waiting for lock on: ' objName, -2))
                    throw OSError('Failed waiting for lock on: ' objName, -2)
                    ; ExitApp()
            }
        } catch as e {
            throw e
        } finally {
            try mtx.Close()
        }
    }

    /**
     * Recursively deep-clones a plain AHK object, severing all references
     * @param {Object} obj the object to deep clone
     * @returns {Object|Map|Array} a fully independent copy
     */
    static deepClone(obj) {
        if !IsObject(obj)
            return obj

        ;// Type() only reflects local metadata, which is lost once `obj` has crossed a
        ;// ComObjActive boundary (eg. cloning KSA from a script other than Core
        ;// Functionality.ahk) - everything comes back generically as "ComObject"
        ;// regardless of what it really is underneath. Real method/property CALLS still
        ;// get forwarded correctly though, so duck-type instead of relying on Type().
        isEnumerable := false
        try {
            for _k, _v in obj
                break
            isEnumerable := true
        }

        if isEnumerable {
            ;// only Array has `.Length` - Map doesn't
            isArray := false
            try {
                obj.Length
                isArray := true
            }
            if isArray {
                newObj := Array()
                len := obj.Length
                newObj.Length := len
                loop len {
                    if obj.Has(A_Index)
                        newObj[A_Index] := IsObject(obj[A_Index]) ? this.deepClone(obj[A_Index]) : obj[A_Index]
                }
                return newObj
            } else {
                newObj := Map()
                try newObj.CaseSense := obj.CaseSense
                for k, v in obj
                    newObj[k] := IsObject(v) ? this.deepClone(v) : v
                return newObj
            }
        }

        ;// not enumerable - plain object or custom class instance
        newObj := Object()
        if !(obj is ComObject) {
            newObj.Base := obj.Base
        } else {
            ;// __Class is just a string, so it marshals across COM fine. If the
            ;// equivalent class is loaded locally too, reattach its prototype so
            ;// methods like a custom __Get still work post-clone.
            try {
                className := obj.__Class
                if className != ""
                    newObj.Base := %className%.Prototype
            }
        }
        for k, v in obj.OwnProps()
            newObj.DefineProp(k, {Value: IsObject(v) ? this.deepClone(v) : v})
        return newObj
    }

    /**
     * Loads a COM object, deep-clones its data into a plain AHK object, severs the COM connection
     * @param {String} [clsid] the clsid of the object to clone
     * @param {Boolean} [inClass=true] whether to check the value of param `clsid` from within the `CLSID_Objs` class map or not. Defaults to `true`
     * @returns {Object | null}
     * */
    static clone(clsid, inClass := true) {
        Critical('On')
        try {
            this.checkCoreFunc()
            baseObj := this.load(clsid, inClass)
            clonedObj := this.deepClone(baseObj)
            baseObj := ""
        } finally {
            Critical('Off')
        }
        if !IsSet(clonedObj)
            return null
        return clonedObj
    }

    /**
     * Writes a single (or multiple) property/properties on a live COM object.
     * @param {String | Map} propName the name of the property to write, or a Map of propertyName -> value pairs to write
     * @param {Any} [value] the value to assign. Required (and only used) if `propName` is a `String`. Ignored if `propName` is a `Map`
     * @param {String} clsid the clsid of the object to write to
     * @param {Boolean} [inClass=true] whether `clsid` should be resolved via the internal map
     * @param {Integer} [timeout=5000] milliseconds to wait for the mutex lock
     * @returns {Boolean} `true` on success, `false` on failure
     */
    static writeProp(clsid, propName, value?, inClass := true, timeout := 5000) {
        Critical('On')
        try {
            this.checkCoreFunc()
            obj := this.load(clsid, inClass, timeout)
            if obj = false {
                return false
            }
            switch Type(propName), 0 {
                case "string":
                    if !IsSet(value) {
                        obj := ""
                        throw ValueError("Parameter #2 (value) must be set when propName is a String", -2)
                    }
                    try {
                        obj.%propName% := value
                    } catch as e {
                        obj := ""
                        throw e
                    }
                case "map":
                    try {
                        for name, val in propName
                            obj.%name% := val
                    } catch as e {
                        obj := ""
                        throw e
                    }
                default: throw TypeError("Incorrect Parameter Type", -2, Type(propName))
            }
            obj := ""
            return true
        } finally {
            Critical('Off')
        }
    }

    /**
     * Loads a COM object, reads a single (or multiple) property/properies from it, and returns a safe local copy without deep-cloning the entire object graph like `clone()` does.
     * @param {String} clsid the clsid of the object to read from
     * @param {String | Array} propName the name of the property you want, or an array of properties
     * @param {Boolean} [inClass=true] whether `clsid` should be resolved via the internal map
     * @param {Integer} [timeout=5000] milliseconds to wait for the mutex lock
     * @returns {Any} if `propName` is a string, the property will be returned in its original state, if `propName` is an array, a Map of all requested properties will be returned
     */
    static loadProp(clsid, propName, inClass := true, timeout := 5000) {
        Critical('On')
        try {
            this.checkCoreFunc()
            obj := this.load(clsid, inClass, timeout)
            if obj = false {
                return false
            }
            switch Type(propName), 0 {
                case "string":
                    try {
                        val := obj.%propName%
                    } catch as e {
                        obj := ""
                        throw e
                    }
                case "array":
                    out := Map()
                    try {
                        for name in propName {
                            val := obj.%name%
                            out[name] := IsObject(val) ? this.deepClone(val) : val
                        }
                    } catch as e {
                        obj := ""
                        throw e
                    }
                default: throw TypeError("Incorrect Parameter Type", -2, Type(propName))
            }
            obj := ""
            return (IsSet(out)) ? out : (IsObject(val) ? this.deepClone(val) : val)
        } finally {
            Critical('Off')
        }
    }
}

; A_Clipboard := CLSID_Objs.generateCLSID()