/************************************************************************
 * @description A collection of functions to interact with, and retrieve information from, bluetooth devices.
 * @author tomshi
 * @date 2026/12/26
 * @version 1.0.1
 ***********************************************************************/
; { \\ #Includes
#Include '%A_Appdata%\tomshi\lib'
#Include Classes\cmd.ahk
#Include Classes\null.ahk
#Include Functions\base64Encode.ahk
; }
class BT {
    static propKeys := Map(
        ;// identity
        "name",          "DEVPKEY_Device_FriendlyName",
        "description",   "DEVPKEY_Device_DeviceDesc",
        "manufacturer",  "DEVPKEY_Device_Manufacturer",
        "instanceId",    "DEVPKEY_Device_InstanceId",
        "containerId",   "DEVPKEY_Device_ContainerId",
        "address",       "{2BD67D8B-8BEB-48D5-87E0-6CDA3428040A} 1",

        ;// status
        "battery",       "{104EA319-6EE2-4701-BD47-8DDBF425BBE5} 2",
        "connected",     "{83DA6326-97A6-4088-9453-A1923F573B29} 15",
        "present",       "DEVPKEY_Device_IsPresent",
        "problemCode",   "DEVPKEY_Device_ProblemCode",
        "lastArrival",   "DEVPKEY_Device_LastArrivalDate",
        "lastRemoval",   "DEVPKEY_Device_LastRemovalDate",

        ;// classification and driver
        "class",         "DEVPKEY_Device_Class",
        "hardwareIds",   "DEVPKEY_Device_HardwareIds",
        "service",       "DEVPKEY_Device_Service",
        "driverVersion", "DEVPKEY_Device_DriverVersion"
    )

    /**
     * Determines if a bluetooth device is currently connected. This function uses `PowerShell` to read the `DEVPKEY_Device_IsConnected` property of any bluetooth device whose name matches.
     * @param {String} deviceName The name (or part of the name) of the bluetooth device. The match is a wildcard match on `FriendlyName`, so `"WH-1000"` will match `"WH-1000XM4"`. To find the exact names, run `Get-PnpDevice -Class Bluetooth | Select FriendlyName` in PowerShell.
     * @param {Integer} [timeout=15000] time in `ms` to wait for PowerShell
     * > ### Note
     * > Calling `PowerShell` is slow (roughly `0.5-1s` per call). If you wish to poll for connection changes, keep your timer interval reasonable.
     * @returns {Boolean | null}
     */
    static isConnected(deviceName, timeout := 15000) {
        if Trim(deviceName) = ""
            throw PropertyError("Device name cannot be blank", -1)

        ps := "Get-PnpDevice -Class Bluetooth | Where-Object { $_.FriendlyName -like '*" deviceName "*' } | "
            . "ForEach-Object { (Get-PnpDeviceProperty -InstanceId $_.InstanceId "
            . "-KeyName '" this.propKeys["connected"] "').Data }"
        output := cmd.result('powershell.exe -c "' ps '"', true, true,, timeout)
        if output.TimedOut
            return null ;throw TimeoutError("Timed out while querying Bluetooth devices", -1)
        switch output.ExitCode {
            case 0: return InStr(output.response, "True") > 0
            ;case 2: throw TargetError("No Bluetooth device found matching: " deviceName, -1)
            ;case 3: throw UnsetError("Device found, but it reports no battery level: " deviceName, -1)
            default: return null ; throw Error("PowerShell failed with exit code " r.ExitCode, -1, r.StdErr)
        }

    }

    /**
     * Gets the battery level of a Bluetooth device.
     * @param {String} deviceName The name (or part of the name) of the bluetooth device. The match is a wildcard match on `FriendlyName`, so `"WH-1000"` will match `"WH-1000XM4"`. To find the exact names, run `Get-PnpDevice -Class Bluetooth | Select FriendlyName` in PowerShell.
     * @param {Integer} [timeout=15000] time in `ms` to wait for PowerShell
     * @returns {Integer | null} battery percentage (0-100)
     */
    static getBattery(deviceName, timeout := 15000) {
        if Trim(deviceName) = ""
            throw PropertyError("Device name cannot be blank", -1)

        script := Format("
        (
        $ProgressPreference = 'SilentlyContinue'
        $ErrorActionPreference = 'Stop'
        $key = '{1}'

        $devices = @(Get-PnpDevice -PresentOnly | Where-Object {
            $_.InstanceId -like 'BTH*' -and $_.FriendlyName -and
            $_.FriendlyName.IndexOf('{NAME}', [StringComparison]::OrdinalIgnoreCase) -ge 0
        })
        if (-not $devices) { exit 2 }

        foreach ($device in $devices) {
            $level = (Get-PnpDeviceProperty -InstanceId $device.InstanceId -KeyName $key).Data
            if ($null -ne $level) {
                Write-Output $level
                exit 0
            }
        }
        exit 3
        )", this.propKeys["battery"])

        ;// double any quote characters PowerShell treats as a single quote
        safeName := RegExReplace(deviceName, "['\x{2018}-\x{201B}]", "$0$0")
        script := StrReplace(script, "{NAME}", safeName)

        ;// -EncodedCommand avoids all command line quoting problems
        r := cmd.result("powershell.exe -NoProfile -NonInteractive -EncodedCommand " Base64Encode(script, "UTF-16"), true, true,, timeout)

        if r.TimedOut
            return null ;throw TimeoutError("Timed out while querying Bluetooth devices", -1)
        switch r.ExitCode {
            case 0: return Integer(Trim(r.StdOut, " `t`r`n"))
            ;case 2: throw TargetError("No Bluetooth device found matching: " deviceName, -1)
            ;case 3: throw UnsetError("Device found, but it reports no battery level: " deviceName, -1)
            default: return null ; throw Error("PowerShell failed with exit code " r.ExitCode, -1, r.StdErr)
        }
    }

    /**
     * Retrieves the properties of one Bluetooth device, including those of its child nodes
     * @param {String} deviceName Name (or part of it). The first matching device is used.
     * @param {Integer} [timeout=15000] time in `ms` to wait for PowerShell
     * @returns {Map | null} property name => value. Missing properties give "".
     */
    static getDeviceTable(deviceName, timeout := 15000) {
        if Trim(deviceName) = ""
            throw ValueError("Device name cannot be blank", -1)

        script := "
        (
        $ProgressPreference = 'SilentlyContinue'
        $all = Get-PnpDevice -PresentOnly | Where-Object { $_.InstanceId -like 'BTH*' }
        $dev = $all |
        Where-Object { $_.FriendlyName -like '*{NAME}*' -and $_.InstanceId -match '^BTH(LE)?\\DEV_' } |
        Select-Object -First 1
        if (-not $dev) { exit 0 }

        $addr = $dev.InstanceId.Split('\')[1].Substring(4)
        $children = $all | Where-Object { $_.InstanceId -like "*$addr*" -and $_.InstanceId -ne $dev.InstanceId }

        @($dev) + @($children) |
        Get-PnpDeviceProperty |
        ForEach-Object {
            $data = @($_.Data) -join ', ' -replace '\s+', ' '
            $_.KeyName, $data -join [char]9
        }
        )"

        ;// double any quote characters PowerShell treats as a single quote
        safeName := RegExReplace(deviceName, "['\x{2018}-\x{201B}]", "$0$0")
        script := StrReplace(script, "{NAME}", safeName)

        r := cmd.result("powershell.exe -NoProfile -NonInteractive -EncodedCommand " Base64Encode(script, "UTF-16"), true, true,, timeout)

        if r.TimedOut
            return null ;throw TimeoutError("Timed out while querying Bluetooth devices", -1)
        if r.ExitCode != 0
            return null ;throw Error("PowerShell failed with exit code " r.ExitCode, -1, r.StdErr)

        props := Map()
        props.CaseSense := "Off"
        props.Default := ""
        Loop Parse r.StdOut, "`n", "`r" {
            parts := StrSplit(A_LoopField, "`t")
            if parts.Length != 2 || parts[2] = ""
                continue
            if !props.Has(parts[1])    ; the main device node comes first, so it wins
                props[parts[1]] := parts[2]
        }
        return props
    }
}