/************************************************************************
 * @description a class to contain often used cmd functions
 * @file cmd.ahk
 * @author tomshi
 * @date 2026/12/30
 * @version 1.3.8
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
     * An optional hook that gets first refusal on every hidden `cmd.result()` call.
     * A program that keeps its own long running command lines (like `mult-dl.ahk`) can set this so the commands go to those instead of starting a new process each time.
     *
     * It is called as `router(command, returnObj, workingDir, timeout)` and returns either `""` (not interested, `result()` carries on as normal) or `{value: ...}`, where `value` is what `result()` should return.
     * Nothing is changed for any script that doesn't set it.
     * @type {Func}
     */
    static router := ""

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
     * @param {Integer} [timeout=0] `0` will wait forever, else the time you wish to wait before termination in `ms`
     * @returns {String | Object}
     * - `returnObj = false`: a string containing `StdOut`, or `StdErr` if `StdOut` is empty.
     * - `returnObj = true`: an object `{response, StdOut, StdErr, ExitCode, TimedOut}`, where `response` is `StdOut`, or `StdErr` if `StdOut` is empty. The shape is the same whether `hide` is `true` or `false`.
     *
     * **`hide = true`** runs through `pipeCommand()` (`CREATE_NO_WINDOW`). If `command` contains any of `& | < > ^ %` it is run through `cmd /S /C "command"` so the shell can interpret those operators. Otherwise it is launched directly, and if that launch throws it falls back to `cmd /S /C`.
     *
     * **`hide = false`** runs through `WScript.Shell.Exec` as `cmd /C`. Output is captured, so it is **not** displayed in the window. `workingDir` is applied with `cd /d`.
     *
     * Always check `ExitCode` for success rather than testing whether the output is empty.
     */
    static result(command, hide := true, returnObj := false, workingDir := "", timeout := 0) {
        if (hide != true && hide != false) || (returnObj != true && returnObj != false) || Type(command) != "string" {
            ;// throw
            errorLog(PropertyError("Incorrect value type in Parameter #1", -1),,, 1)
            return
        }
        if hide && IsObject(cmd.router) {
            routed := cmd.router.Call(command, returnObj, workingDir, timeout)
            if IsObject(routed)
                return routed.value
        }
        if !hide {
            if (workingDir != "")
                command := 'cd /d "' workingDir '" && ' command
            shell := ComObject("WScript.Shell")
            exec  := shell.Exec(A_ComSpec ' /S /C "' command '"')

            timedOut := false
            if timeout {
                deadline := A_TickCount + timeout
                while exec.Status = 0 {
                    if A_TickCount > deadline {
                        timedOut := true
                        try RunWait(A_ComSpec ' /C taskkill /F /T /PID ' exec.ProcessID,, "Hide")
                        try exec.Terminate()
                        break
                    }
                    Sleep(25)
                }
            }

            stdOut := stdErr := ""
            if !timedOut {
                stdOut := exec.StdOut.ReadAll()
                stdErr := exec.StdErr.ReadAll()
            }
            resp := cmd.__whichOutput(stdOut, stdErr)
            if !returnObj
                return resp
            return {response: resp, StdOut: stdOut, StdErr: stdErr, ExitCode: exec.ExitCode, TimedOut: timedOut}
        }

        shellCmd := A_ComSpec ' /S /C "' command '"'
        unquoted := RegExReplace(command, '"[^"]*"')
        if RegExMatch(unquoted, "[&|<>^%]")
            r := pipeCommand(shellCmd, workingDir, returnObj,,, timeout)
        else {
            try r := pipeCommand(command, workingDir, returnObj,,, timeout)
            catch
                r := pipeCommand(shellCmd, workingDir, returnObj,,, timeout)
        }

        if !returnObj
            return r
        return {response: this.__whichOutput(r.StdOut, r.StdErr), StdOut: r.StdOut, StdErr: r.StdErr, ExitCode: r.ExitCode, TimedOut: r.TimedOut}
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
                        errorLog(Error("cmd.httpGet(): " e.Message, -2), "url: " url)
                        return null
                    }
                    sleep(150 * A_Index)
                    continue
                }
                errorLog(Error("cmd.httpGet(): " e.Message, -2), "url: " url)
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
        pos := 1
        while colon := InStr(driveList, ":",,, pos) {
            pos := colon + 1
            letter := SubStr(driveList, colon-1, 1)
            if !(backslash := InStr(driveList, "\\",, colon, 1))
                continue
            pathEnd := InStr(driveList, A_Space,, backslash, 1)
            if !pathEnd
                continue
            drives.Set(letter, SubStr(driveList, backslash, pathEnd-backslash))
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

    /**
     * Runs a command hidden and passes each line of its output (stdout & stderr) to `onLine` as it arrives.
     *
     * @ai_disclosure this function is ai generated; this side of programming is unfortunately well outside my knowledge.
     * @param {String} cmdLine the command to run. This is run directly, not through cmd.exe
     * @param {Func} onLine the function to receive each line
     * @param {Object} state `{job, cancelFile, cancelAll}` used to cancel the process
     * @returns {Integer} the exit code, or `-1` if the process was cancelled before starting or couldn't be started
     */
    __runStream(cmdLine, onLine, state) {
        state.endedAt := 0, state.forced := false
        if state.cancelFile || state.cancelAll
            return -1
        hRead := 0, hWrite := 0, code := 0, avail := 0, got := 0
        sa := Buffer(A_PtrSize * 3, 0)
        NumPut("UInt", sa.Size, sa, 0)
        NumPut("Int", 1, sa, A_PtrSize * 2)                      ; bInheritHandle
        if !DllCall("CreatePipe", "Ptr*", &hRead, "Ptr*", &hWrite, "Ptr", sa, "UInt", 0)
            return -1
        DllCall("SetHandleInformation", "Ptr", hRead, "UInt", 1, "UInt", 0)   ; read end not inherited

        x64 := (A_PtrSize = 8)
        si := Buffer(x64 ? 104 : 68, 0)
        NumPut("UInt", si.Size, si, 0)
        NumPut("UInt", 0x100, si, x64 ? 60 : 44)                 ; STARTF_USESTDHANDLES
        NumPut("Ptr", hWrite, si, x64 ? 88 : 60)                 ; hStdOutput
        NumPut("Ptr", hWrite, si, x64 ? 96 : 64)                 ; hStdError
        pi := Buffer(A_PtrSize * 2 + 8, 0)
        cmdBuf := Buffer((StrLen(cmdLine) + 1) * 2, 0)
        StrPut(cmdLine, cmdBuf)

        ok := DllCall("CreateProcess", "Ptr", 0, "Ptr", cmdBuf, "Ptr", 0, "Ptr", 0, "Int", true
            , "UInt", 0x08000004, "Ptr", 0, "Ptr", 0, "Ptr", si, "Ptr", pi)   ; CREATE_NO_WINDOW | CREATE_SUSPENDED
        DllCall("CloseHandle", "Ptr", hWrite)
        if !ok {
            DllCall("CloseHandle", "Ptr", hRead)
            return -1
        }
        hProc := NumGet(pi, 0, "Ptr")
        hThread := NumGet(pi, A_PtrSize, "Ptr")

        ;// a job also catches child processes (ie. chocolatey's ffmpeg shim starts the real ffmpeg)
        job := DllCall("CreateJobObject", "Ptr", 0, "Ptr", 0, "Ptr")
        info := Buffer(A_PtrSize = 8 ? 144 : 112, 0)             ; JOBOBJECT_EXTENDED_LIMIT_INFORMATION
        NumPut("UInt", 0x2000, info, 16)                         ; JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE
        DllCall("SetInformationJobObject", "Ptr", job, "Int", 9, "Ptr", info, "UInt", info.Size)
        DllCall("AssignProcessToJobObject", "Ptr", job, "Ptr", hProc)
        state.job := job
        if state.cancelFile || state.cancelAll                   ; clicked while starting up
            DllCall("TerminateJobObject", "Ptr", job, "UInt", 1)
        else
            DllCall("ResumeThread", "Ptr", hThread)
        DllCall("CloseHandle", "Ptr", hThread)

        buf := Buffer(4096)
        acc := Buffer(8192), accLen := 0
        loop {
            ;// ffmpeg has written the whole file but hasn't closed, so stop waiting on it
            if state.endedAt && A_TickCount - state.endedAt > 7500 {
                state.forced := true
                DllCall("TerminateJobObject", "Ptr", job, "UInt", 0)
                break
            }
            DllCall("PeekNamedPipe", "Ptr", hRead, "Ptr", 0, "UInt", 0, "Ptr", 0, "UInt*", &avail, "Ptr", 0)
            if avail {
                DllCall("ReadFile", "Ptr", hRead, "Ptr", buf, "UInt", Min(avail, buf.Size), "UInt*", &got, "Ptr", 0)
                if accLen + got > acc.Size
                    acc.Size := Max(acc.Size * 2, accLen + got)
                DllCall("RtlMoveMemory", "Ptr", acc.Ptr + accLen, "Ptr", buf, "UPtr", got)
                accLen += got

                start := 0
                loop accLen {
                    i := A_Index - 1
                    if NumGet(acc, i, "UChar") != 10
                        continue
                    if i > start
                        onLine(RTrim(StrGet(acc.Ptr + start, i - start, "UTF-8"), "`r"))
                    start := i + 1
                }
                if start > 0 {
                    accLen -= start
                    if accLen > 0
                        DllCall("RtlMoveMemory", "Ptr", acc.Ptr, "Ptr", acc.Ptr + start, "UPtr", accLen)
                }
                continue
            }
            if DllCall("WaitForSingleObject", "Ptr", hProc, "UInt", 0) = 0 {
                DllCall("PeekNamedPipe", "Ptr", hRead, "Ptr", 0, "UInt", 0, "Ptr", 0, "UInt*", &avail, "Ptr", 0)
                if !avail
                    break
                continue
            }
            Sleep(40)
        }
        if accLen > 0
            onLine(RTrim(StrGet(acc.Ptr, accLen, "UTF-8"), "`r`n"))
        DllCall("GetExitCodeProcess", "Ptr", hProc, "UInt*", &code)
        if state.forced
            code := 0 ;// the output is complete, don't treat it as a failure
        DllCall("CloseHandle", "Ptr", hProc)
        DllCall("CloseHandle", "Ptr", hRead)
        state.job := 0
        DllCall("CloseHandle", "Ptr", job)
        return code
    }
}