/************************************************************************
 * @description a class to contain often used cmd functions
 * @file cmd.ahk
 * @author tomshi
 * @date 2026/12/01
 * @version 1.3.4
 ***********************************************************************/

; { \\ #Includes
#Include "%A_Appdata%\tomshi\lib"
#Include Classes\errorLog.ahk
#Include Classes\obj.ahk
#Include Classes\explorer.ahk
#Include Classes\ptf.ahk
#Include Other\pipeCommand.ahk
; }

class cmd {
    /**
     * A wrapper function to quickly send custom commands to the command line
     * @param {Boolean} [admin=false] is whether you want the commandline to be run elevated
     * @param {Boolean} [wait=true] whether you want this function to use `RunWait()` or `Run()`. It will default to `RunWait()`
     * @param {Boolean} [keepWindow=false] whether you wish for the cmd window to remain once it has finished excecuting your command
     * @param {Varadic | String} runParams* the paramaters you wish to pass to run()
     * ```
     * runParams[1] ;// the command you wish to pass to run()
     * runParams[2] ;// the workingdir you wish run() to use
     * runParams[3] ;// any options you wish to pass to run()
     * ```
     * @returns {Object | Integer | Boolean}
     * - `wait = true`: an object `{exitCode, PID}`. If `Run` throws, the error is logged and both properties are `null`.
     * - `wait = false`: the PID as an integer. If `Run` throws, the error is logged and `false` is returned.
     */
    static run(admin := false, wait := true, keepWindow := false, runParams*) {
        if runParams.Length > 3 {
            ;// throw
            errorLog(ValueError("Too many Parameters passed to function", -1),,, 1)
        }
        elevation  := (admin = true) ? "*RunAs " : ""
        defaultDir := (admin = true) ? A_WinDir "\System32" : ptf.UserProfile
        Params := ["", defaultDir, ""]
        if IsSet(runParams) {
            for i, v in runParams {
                if IsSet(v)
                    {
                        Params.RemoveAt(i)
                        Params.InsertAt(i, v)
                    }
            }
        }
        commandOrKeep := (keepWindow = true) ? "/k" : "/c"
        command := Params[1]
        if (admin = true && Params[2] != defaultDir && DirExist(Params[2]))
            command := Format('cd /d "{}" && {}', Params[2], command)

        try {
            switch wait {
                case false:
                    Run(elevation A_ComSpec A_Space commandOrKeep A_Space command, Params[2], Params[3], &returnPID)
                    return returnPID
                default:
                    var := RunWait(elevation A_ComSpec A_Space commandOrKeep A_Space command, Params[2], Params[3], &returnPID)
                    return {exitCode: var, PID: returnPID}
            }
        } catch as err {
            errorLog(err)
            switch wait {
                case false: return false
                default: return {exitCode: null, PID: null}
            }
        }
    }

    /**
     * Internal helper. Picks which output stream to treat as the response.
     * @param {String} stOutput the standard output
     * @param {String} erOutput the standard error
     * @returns {String} `stOutput` if it isn't empty, otherwise `erOutput`
     */
    static __whichOutput(stOutput, erOutput) => ((stOutput != "") ? stOutput : erOutput)

    /**
     * This function sends commands to the commandline and returns the response and, optionally, the exit code.
     * @link `!hide` code orginally from [here](https://lexikos.github.io/v2/docs/commands/Run.htm#Examples)
     * @link `hide` code originally from [here](https://discord.com/channels/115993023636176902/1209347616513720342/1209485394270224406)
     * @author lexikos, DepthTrawler, g33k
     * @param {String} command is the command you wish to send to the commandline
     * @param {Boolean} [hide=true] whether you wish for the command to run with no visible window
     * @param {Boolean} [returnObj=false] whether you wish for the function to return a string containing the response or an object containing the response, both output streams and the `ExitCode`
     * @param {String} [workingDir=""] the working dir to use
     * @returns {String | Object}
     * - `returnObj = false`: a string containing `StdOut`, or `StdErr` if `StdOut` is empty.
     * - `returnObj = true`: an object `{response, StdOut, StdErr, ExitCode}`, where `response` is `StdOut`, or `StdErr` if `StdOut` is empty. The shape is the same whether `hide` is `true` or `false`.
     *
     * **`hide = true`** runs through `pipeCommand()` (`CREATE_NO_WINDOW`). If `command` contains any of `& | < > ^ %` it is run through `cmd /S /C "command"` so the shell can interpret those operators. Otherwise it is launched directly, and if that launch throws it falls back to `cmd /S /C`.
     *
     * **`hide = false`** runs through `WScript.Shell.Exec` as `cmd /C`. Output is captured, so it is **not** displayed in the window. `workingDir` is applied with `cd /d`.
     *
     * Always check `ExitCode` for success rather than testing whether the output is empty.
     */
    static result(command, hide := true, returnObj := false, workingDir := "") {
        if (hide != true && hide != false) || (returnObj != true && returnObj != false) || Type(command) != "string" {
            ;// throw
            errorLog(PropertyError("Incorrect value type in Parameter #1", -1),,, 1)
            return
        }
        if !hide {
            if (workingDir != "")
                command := 'cd /d "' workingDir '" && ' command
            shell  := ComObject("WScript.Shell")
            exec   := shell.Exec(A_ComSpec " /C " command)
            stdOut := exec.StdOut.ReadAll()
            stdErr := exec.StdErr.ReadAll()
            resp   := cmd.__whichOutput(stdOut, stdErr)
            if !returnObj
                return resp
            return {response: resp, StdOut: stdOut, StdErr: stdErr, ExitCode: exec.ExitCode}
        }

        shellCmd := A_ComSpec ' /S /C "' command '"'
        unquoted := RegExReplace(command, '"[^"]*"')
        if RegExMatch(unquoted, "[&|<>^%]")
            r := pipeCommand(shellCmd, workingDir, returnObj)
        else {
            try r := pipeCommand(command, workingDir, returnObj)
            catch
                r := pipeCommand(shellCmd, workingDir, returnObj)
        }

        if !returnObj
            return r
        return {response: this.__whichOutput(r.StdOut, r.StdErr), StdOut: r.StdOut, StdErr: r.StdErr, ExitCode: r.ExitCode}
    }

    /**
     * Uses a ComObject to make an HTTP GET request, retrying when the connection is dropped.
     * @param {String} url the url string to send over com
     * @param {Boolean} [async=false] if `false`, `Send()` blocks until the response arrives; if `true`, `Send()` returns immediately and `WaitForResponse()` then blocks until the response is ready. Either way this function does not return until the request completes.
     * @param {Integer} [retries=3] the total number of attempts to make (not additional retries) when the connection is terminated abnormally
     * @param {Integer} [timeoutMs=5000] per-stage timeout in `ms`, applied separately to each of the DNS resolve, connect, send, and receive stages. Use `0` to wait indefinitely
     * @returns {String | null} the response text, or null if the request failed
     */
    static httpGet(url, async := false, retries := 3, timeoutMs := 5000) {
        loop retries {
            try {
                whr := ComObject("WinHttp.WinHttpRequest.5.1")
                whr.SetTimeouts(timeoutMs, timeoutMs, timeoutMs, timeoutMs)
                whr.Open("GET", url, async)
                whr.SetRequestHeader("User-Agent", "Mozilla/5.0 (Windows NT 10.0; Win64; x64)")
                whr.SetRequestHeader("Connection", "close")
                whr.Send()
                if async
                    whr.WaitForResponse(timeoutMs = 0 ? -1 : timeoutMs / 1000)
                return whr.ResponseText
            } catch as e {
                if InStr(e.Message, "The connection with the server was terminated abnormally") {
                    if A_Index >= retries {
                        errorLog(e)
                        return null
                    }
                    sleep(150 * A_Index)
                    continue
                }
                errorLog(e)
                return null
            }
        }
    }

    static deleteMappedDrive(driveLocation) => this.run(,,, Format("net use {}: /delete", Chr(64+driveLocation)))

    /**
     * This function will unmap the desired mapped drive location, then remap your desired drive letter to the desired ip address.
     * @param {Integer} driveLocation The numeric position of the drive letter in the alphabet (`1` = `A`, `14` = `N`, etc). Do **not** include `:`
     * @param {String} networkLocation the ip location of your network drive
     * @param {Boolean} [persistent=true] whether you wish for the drive mapping to remain after system events like `shutdown/restart`
     */
    static mapDrive(driveLocation, networkLocation, persistent := true) {
        this.deleteMappedDrive(driveLocation)
        ;// net use N: \\192.168.20.5\storage
        keepDrive := (persistent = true) ? "/persistent:yes" : ""
        this.run(,,, Format("net use {}: {} {}", Chr(64+driveLocation), networkLocation, keepDrive))
    }

    /**
     * This function determines any in use drive letters that are taken up by mapped network locations
     * @returns {Map} a map containing which drive letters are already mapped & what their mapped locations are
     */
    static inUseDrives() {
        drives := Map()
        driveList := this.result("net use")
        loop {
            if !colon := InStr(driveList, ":",,, A_Index)
                break
            letter := SubStr(driveList, colon-1, 1)
            path   := SubStr(driveList, backslash := InStr(driveList, "\\",, colon, 1), InStr(driveList, A_Space,, backslash, 1)-backslash)
            drives.Set(letter, path)
        }
        return drives
    }

    /**
     * runs windows explorer and selects the requested file. If the requested file doesn't exist, but the directory does, the function will fallback to just opening the directory
     * @param {String} [fullPath] the full path of the file you wish to select
     * @param {Boolean} [wait=false] determine whether to use `Run` or `RunWait`. Defaults to `false` (`Run`)
     * @param {Boolean} [doubleCheck=false] determines whether to double check that the requested file has been selected after a `1.5s` delay. This can be helpful for processes like `ffmpeg` that may not completely release the file until the operation is completed. Defautls to `false`
     * @returns {Boolean}
     */
    static exploreAndHighlight(fullpath, wait := false, doubleCheck := false) {
        checkFile := FileExist(fullpath)
        if !checkFile || InStr(checkFile, "D") {
            split := obj.SplitPath(fullpath)
            if DirExist(split.Dir) {
                (wait = false) ? Run('explore "' split.Dir '"') : RunWait('explore "' split.Dir '"')
                return true
            }
            return false
        }
        (wait = false) ? Run(A_ComSpec ' /c explorer.exe /select, "' fullpath '"',, "Hide") : RunWait(A_ComSpec ' /c explorer.exe /select, "' fullpath '"',, "Hide")
        if doubleCheck = true {
            SetTimer((*) => explorer.selectFileInOpenWindow(fullpath, false), -1500)
        }
    }
}