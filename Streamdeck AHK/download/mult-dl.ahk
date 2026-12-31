/************************************************************************
 * @description a small gui to quickly download videos in multiple different ways
 * @author tomshi
 * @date 2026/12/31
 * @ai_disclosure this script is ai assisted. GUI development really isn't my strong suit, or what I enjoy doing - and the intricacies of lower level windows api's/dlls are way outisde my knowledge base. As a result this script has only exponentially improved since getting assistance. Pull requests to unslop are always welcome.
 * Built with `AxAHK` (https://github.com/owhs/axahk).
 *
 * Installs itself (to `%LocalAppData%\Programs\mult-dl`) and keeps its own copies of `yt-dlp`, `deno`, `ffmpeg` & `ffprobe` in `bin\`.
 * Each of those has its own command line that is started once and reused, with its own tab in the console.
 ***********************************************************************/
global currentVer := "2.0.0-b6"
A_ScriptName := "mult-dl"
setupTitle := "Setup - mult-dl" ;// title of the install / uninstall windows
;@Ahk2Exe-SetMainIcon E:\Github\ahk\Support Files\Icons\myscript.ico
;@Ahk2Exe-SetCompanyName Tomshi
;@Ahk2Exe-SetCopyright Copyright (C) 2025
;@Ahk2Exe-SetDescription GUI to interact with yt-dlp in different ways
;@Ahk2Exe-Let U_AxLib = %A_ScriptDir%\..\..\lib\Other\AxAHK\lib

#Requires AutoHotkey v2.0
; { \\ #Includes
#Include '%A_Appdata%\tomshi\lib'
#Include Classes\ytdlp.ahk
#Include Classes\switchTo.ahk
#Include Classes\explorer.ahk
#Include Classes\cmd.ahk
#Include Functions\useNVENC.ahk
#Include Functions\getLocalVer.ahk
#Include Functions\isURL.ahk
#Include Other\AxAHK\lib\AxGui.ahk
#Include Other\AxAHK\lib\AxAssets.ahk
; }

#SingleInstance Off
uninstalling := false
for a in A_Args {
    if a = "/uninstall"
        uninstalling := true
}
if !uninstalling {
    ;// exact titles, on AutoHotkey windows only: by default AutoHotkey matches any window that merely *contains* the text (ie. an Explorer window of the install folder)
    SetTitleMatchMode(3)
    ;// a downloaded copy named like an installer / patcher asks for the running program to be closed, instead of just bringing it to the front
    ;// (`A_ScriptName` has been overwritten above, so the file name comes from the full path)
    SplitPath(A_ScriptFullPath,,,, &fileName)
    if A_IsCompiled && RTrim(A_ScriptDir, "\") != EnvGet("LOCALAPPDATA") "\Programs\mult-dl"
        && RegExMatch(fileName, "i)[-_ .](install|installer|setup|patch|patcher|update|updater|upgrade)(?![a-z])") {
        while WinExist(A_ScriptName " ahk_class AutoHotkeyGUI") {
            if MsgBox("mult-dl is currently running. Close it, then click Retry to continue.", setupTitle, "RetryCancel Icon!") = "Cancel"
                ExitApp()
        }
    }
    if (win := WinExist(A_ScriptName " ahk_class AutoHotkeyGUI")) || (win := WinExist(setupTitle " ahk_class AutoHotkeyGUI")) {
        WinActivate(win)
        ExitApp()
    }
    SetTitleMatchMode(2)
}

try {
    if !A_IsCompiled && FileExist(ptf.Icons "\multDL.ico") {
        TraySetIcon(ptf.Icons "\multDL.ico")
        ;// its own taskbar identity, otherwise Windows groups the window under AutoHotkey and shows AutoHotkey's icon
        try DllCall("shell32\SetCurrentProcessExplicitAppUserModelID", "WStr", "Tomshiii.MultiDownload")
    }
}

/**
 * A command prompt (`cmd.exe`) that is started once and then reused for every command, instead of spawning a new process for each one.
 * Commands are written to its stdin, followed by an `echo` of a unique marker so the end of the output (and the exit code) can be told apart.
 * Its output is read from a pipe, so nothing is ever shown on screen and the GUI keeps responding while a command runs.
 *
 * Each instance is its own command line: `multiDL` keeps one for `yt-dlp`, one for `ffmpeg`, one for `ffprobe` and one for everything else (`App`),
 * and each one logs to its own tab in the console.
 */
class PersistShell {
    name := "", key := "", workDir := "", exe := ""
    proc := 0, hIn := 0, hOut := 0, pid := 0, job := 0
    busy := false, seq := 0, confSeq := 0
    acc := 0, accLen := 0

    ;// callbacks the owner can set
    logFn    := ""   ;// (text, kind, toConsole) every command (`"in"`) and output line (`"out"`) is passed here
    noiseFn  := ""   ;// (line) => true to keep a line (like progress updates) out of the console tab, it still goes to the file
    abortFn  := ""   ;// () => true to stop a command from starting
    pausedFn := ""   ;// () => true while the owner is paused, a command that starts then is paused as well

    __New(name, workDir := "") {
        this.name := name
        this.workDir := workDir
        this.acc := Buffer(65536)
    }

    __Delete() {
        this.Close()
    }

    /** starts the command line if it isn't already running. Returns whether it is ready */
    Start() {
        if this.proc && this.__alive()
            return true
        this.Close()
        x64 := (A_PtrSize = 8)
        sa := Buffer(A_PtrSize * 3, 0)
        NumPut("UInt", sa.Size, sa, 0)
        NumPut("Int", 1, sa, A_PtrSize * 2)                      ; bInheritHandle
        inR := 0, inW := 0, outR := 0, outW := 0
        if !DllCall("CreatePipe", "Ptr*", &inR, "Ptr*", &inW, "Ptr", sa, "UInt", 0)
            return false
        if !DllCall("CreatePipe", "Ptr*", &outR, "Ptr*", &outW, "Ptr", sa, "UInt", 0) {
            DllCall("CloseHandle", "Ptr", inR)
            DllCall("CloseHandle", "Ptr", inW)
            return false
        }
        DllCall("SetHandleInformation", "Ptr", inW, "UInt", 1, "UInt", 0)    ; our ends aren't inherited
        DllCall("SetHandleInformation", "Ptr", outR, "UInt", 1, "UInt", 0)

        si := Buffer(x64 ? 104 : 68, 0)
        NumPut("UInt", si.Size, si, 0)
        NumPut("UInt", 0x100, si, x64 ? 60 : 44)                 ; STARTF_USESTDHANDLES
        NumPut("Ptr", inR, si, x64 ? 80 : 56)                    ; hStdInput
        NumPut("Ptr", outW, si, x64 ? 88 : 60)                   ; hStdOutput
        NumPut("Ptr", outW, si, x64 ? 96 : 64)                   ; hStdError
        pi := Buffer(A_PtrSize * 2 + 8, 0)
        cmdBuf := Buffer(1024, 0)
        StrPut(A_ComSpec " /Q /D /K", cmdBuf)                    ; no echo, ignore AutoRun, stay open
        wd := (this.workDir != "" && DirExist(this.workDir)) ? this.workDir : ""
        dirBuf := Buffer((StrLen(wd) + 1) * 2, 0)
        StrPut(wd, dirBuf)

        ok := DllCall("CreateProcess", "Ptr", 0, "Ptr", cmdBuf, "Ptr", 0, "Ptr", 0, "Int", true
            , "UInt", 0x08000004, "Ptr", 0, "Ptr", (wd != "") ? dirBuf : 0, "Ptr", si, "Ptr", pi)   ; CREATE_NO_WINDOW | CREATE_SUSPENDED
        DllCall("CloseHandle", "Ptr", inR)                       ; the child's ends
        DllCall("CloseHandle", "Ptr", outW)
        if !ok {
            DllCall("CloseHandle", "Ptr", inW)
            DllCall("CloseHandle", "Ptr", outR)
            return false
        }
        this.proc := NumGet(pi, 0, "Ptr")
        hThread := NumGet(pi, A_PtrSize, "Ptr")
        this.pid := NumGet(pi, A_PtrSize * 2, "UInt")
        this.hIn := inW
        this.hOut := outR
        this.accLen := 0

        ;// everything it starts joins a job, so it can be paused/stopped as a group and nothing outlives the program
        this.job := DllCall("CreateJobObject", "Ptr", 0, "Ptr", 0, "Ptr")
        info := Buffer(x64 ? 144 : 112, 0)                       ; JOBOBJECT_EXTENDED_LIMIT_INFORMATION
        NumPut("UInt", 0x2000, info, 16)                         ; JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE
        DllCall("SetInformationJobObject", "Ptr", this.job, "Int", 9, "Ptr", info, "UInt", info.Size)
        DllCall("AssignProcessToJobObject", "Ptr", this.job, "Ptr", this.proc)
        DllCall("ResumeThread", "Ptr", hThread)
        DllCall("CloseHandle", "Ptr", hThread)

        ;// utf-8 for anything with accents / emoji in a path, then wait until it answers
        this.__write("@echo off`r`nchcp 65001 >nul`r`necho @@READY@@`r`n")
        ready := false
        gotLine(line) {
            if InStr(line, "@@READY@@")
                ready := true
        }
        t0 := A_TickCount
        while !ready && A_TickCount - t0 < 8000 {
            if this.__fill()
                this.__split(gotLine)
            else
                Sleep(20)
        }
        return ready
    }

    /**
     * Runs a command line and waits for it to finish. The GUI keeps responding while it waits.
     * A command line that is already busy declines: waiting here would block the very thread that has to finish first.
     * @param {String} cmdLine the command, exactly as you would type it
     * @param {Func} onLine called with each line of output as it arrives
     * @param {String} display what to show in the log instead of `cmdLine`
     * @returns {Object} `{exitCode, out}`
     */
    Run(cmdLine, onLine := "", display := "") {
        if this.busy || !this.Start()
            return {exitCode: -1, out: ""}
        this.busy := true
        try
            r := this.__run(cmdLine, onLine, display)
        finally
            this.busy := false
        return r
    }

    /**
     * Runs `yt-dlp` with its options written to a config file, instead of typed on the command line.
     * That way unicode in a title or path, quotes, `&` and `%` never have to survive `cmd.exe`
     * @param {Array} tokens every argument as its own item, without any quoting
     */
    RunOpts(tokens, onLine := "") {
        DirCreate(this.workDir "\run")
        conf := this.workDir "\run\" this.key "-" (++this.confSeq) ".conf"
        text := "", shown := ""
        for t in tokens {
            text .= '"' StrReplace(StrReplace(t, "\", "\\"), '"', '\"') '"' "`n"
            shown .= (InStr(t, " ") ? '"' t '"' : t) " "
        }
        try FileDelete(conf)
        f := FileOpen(conf, "w", "UTF-8-RAW")
        f.Write(text)
        f.Close()
        r := this.Run(this.exe ' --config-locations "' conf '"', onLine, this.exe " " RTrim(shown))
        try FileDelete(conf)
        return r
    }

    __run(cmdLine, onLine, display) {
        this.seq++
        marker := "@@END" this.seq "@@"
        this.__log("> " (display != "" ? display : cmdLine), "in")
        if IsObject(this.abortFn) && this.abortFn.Call()
            return {exitCode: -1, out: ""}
        ;// the `<nul` stops a tool from reading (and eating) the lines meant for this command line
        this.__write(cmdLine " <nul`r`necho " marker "%errorlevel%`r`n")

        out := "", code := -1, found := false
        ;// only a command that *starts* while paused needs pausing here. Pausing one that is already running is done by `Ctl()`,
        ;// and suspending it a second time would mean a single resume no longer wakes it
        pauseOnStart := IsObject(this.pausedFn) && this.pausedFn.Call()
        emit(line) {
            if line = ""
                return
            if StrLen(out) < 1000000
                out .= line "`n"
            noisy := IsObject(this.noiseFn) ? this.noiseFn.Call(line) : false
            this.__log(line, "out", !noisy)
            if IsObject(onLine)
                onLine(line)
        }
        gotLine(line) {
            line := RegExReplace(line, "\x1B\[[0-9;?]*[ -/]*[@-~]") ;// terminal colour codes
            ;// a `C:\folder>` prompt must never end up in a result: callers read these as numbers, codec names and file names
            line := RegExReplace(line, '^(?:[A-Za-z]:\\[^<>"|?*]*>)+')
            if RegExMatch(line, marker "(-?\d+)", &m) {
                before := SubStr(line, 1, m.Pos[0] - 1)   ; a tool that ended without a newline leaves its last text on this line
                if before != ""
                    emit(before)
                code := Integer(m[1])
                found := true
                return
            }
            emit(line)
        }

        t0 := A_TickCount
        loop {
            if this.__fill() {
                this.__split(gotLine)
                if found
                    break
                continue
            }
            if !this.__alive()
                break
            if pauseOnStart && A_TickCount - t0 > 250 {
                pauseOnStart := false
                if this.pausedFn.Call()
                    this.Ctl("pause")
            }
            Sleep(30)
        }
        this.accLen := 0
        return {exitCode: code, out: out}
    }

    /**
     * acts on everything this command line has started (but not the command line itself), and notes it in the log. action: `"pause"`, `"resume"` or `"stop"`
     * @returns {Array} the names of the processes it acted on
     */
    Ctl(action) {
        done := []
        if !this.job
            return done
        buf := Buffer(8 + A_PtrSize * 256, 0)                    ; JOBOBJECT_BASIC_PROCESS_ID_LIST
        if !DllCall("QueryInformationJobObject", "Ptr", this.job, "Int", 3, "Ptr", buf, "UInt", buf.Size, "Ptr", 0)
            return done
        loop NumGet(buf, 4, "UInt") {
            pid := NumGet(buf, 8 + (A_Index - 1) * A_PtrSize, "UPtr")
            if pid = this.pid
                continue
            if !h := DllCall("OpenProcess", "UInt", 0x1801, "Int", 0, "UInt", pid, "Ptr")   ; QUERY_LIMITED | SUSPEND_RESUME | TERMINATE
                continue
            name := PersistShell.__exeName(h)
            if name != "conhost.exe" && name != "openconsole.exe" {   ; the console host belongs to the command line
                switch action {
                    case "pause":  DllCall("ntdll\NtSuspendProcess", "Ptr", h)
                    case "resume": DllCall("ntdll\NtResumeProcess", "Ptr", h)
                    case "stop":   DllCall("TerminateProcess", "Ptr", h, "UInt", 1)
                }
                done.Push(name)
            }
            DllCall("CloseHandle", "Ptr", h)
        }
        if done.Length {
            list := ""
            for n in done
                list .= (A_Index = 1 ? "" : ", ") n
            this.__log("> " (action = "stop" ? "stopped" : action "d") ": " list, "in")
        }
        return done
    }

    Close() {
        if this.job {
            DllCall("TerminateJobObject", "Ptr", this.job, "UInt", 1)
            DllCall("CloseHandle", "Ptr", this.job)
            this.job := 0
        }
        for prop in ["hIn", "hOut", "proc"] {
            if this.%prop% {
                DllCall("CloseHandle", "Ptr", this.%prop%)
                this.%prop% := 0
            }
        }
        this.pid := 0
        this.accLen := 0
    }

    static __exeName(h) {
        size := 520
        buf := Buffer(size * 2, 0)
        if DllCall("QueryFullProcessImageNameW", "Ptr", h, "UInt", 0, "Ptr", buf, "UInt*", &size)
            return StrLower(RegExReplace(StrGet(buf), "^.*\\"))
        return ""
    }

    __alive() => this.proc && DllCall("WaitForSingleObject", "Ptr", this.proc, "UInt", 0) != 0

    __log(text, kind, toConsole := true) {
        if IsObject(this.logFn)
            this.logFn.Call(text, kind, toConsole)
    }

    __write(text) {
        n := StrPut(text, "UTF-8") - 1
        buf := Buffer(n + 1)
        StrPut(text, buf, "UTF-8")
        w := 0
        return DllCall("WriteFile", "Ptr", this.hIn, "Ptr", buf, "UInt", n, "UInt*", &w, "Ptr", 0)
    }

    /** reads whatever output is waiting. Returns the number of bytes read */
    __fill() {
        avail := 0
        if !this.hOut || !DllCall("PeekNamedPipe", "Ptr", this.hOut, "Ptr", 0, "UInt", 0, "Ptr", 0, "UInt*", &avail, "Ptr", 0)
            return 0
        if !avail
            return 0
        got := 0
        tmp := Buffer(Min(avail, 32768))
        DllCall("ReadFile", "Ptr", this.hOut, "Ptr", tmp, "UInt", tmp.Size, "UInt*", &got, "Ptr", 0)
        if this.accLen + got > this.acc.Size
            this.acc.Size := Max(this.acc.Size * 2, this.accLen + got)
        DllCall("RtlMoveMemory", "Ptr", this.acc.Ptr + this.accLen, "Ptr", tmp, "UPtr", got)
        this.accLen += got
        return got
    }

    /** passes every complete line that has been read to `handler`. ffmpeg ends its progress lines with a carriage return only, so both count */
    __split(handler) {
        start := 0
        loop this.accLen {
            i := A_Index - 1
            c := NumGet(this.acc, i, "UChar")
            if c != 10 && c != 13
                continue
            if i > start
                handler(RTrim(StrGet(this.acc.Ptr + start, i - start, "UTF-8"), "`r"))
            start := i + 1
        }
        if start > 0 {
            this.accLen -= start
            if this.accLen > 0
                DllCall("RtlMoveMemory", "Ptr", this.acc.Ptr, "Ptr", this.acc.Ptr + start, "UPtr", this.accLen)
        }
    }
}

class multiDL {
    ;// where each tool comes from. yt-dlp is the nightly build, ffmpeg is BtbN's gpl build of the newest release (it includes nvenc).
    ;// `URL_FFMPEG` (the development build) is only used to set up if no release build can be found
    static URL_YTDLP  := "https://github.com/yt-dlp/yt-dlp-nightly-builds/releases/latest/download/yt-dlp.exe"
    static URL_DENO   := "https://github.com/denoland/deno/releases/latest/download/deno-x86_64-pc-windows-msvc.zip"
    static URL_FFMPEG := "https://github.com/BtbN/FFmpeg-Builds/releases/download/latest/ffmpeg-master-latest-win64-gpl.zip"
    static API_FFMPEG := "https://api.github.com/repos/BtbN/FFmpeg-Builds/releases/tags/latest"
    ;// license files, kept in `licenses\`. yt-dlp's release carries none of its own (its notes point at these two), deno's zip contains only deno.exe.
    ;// ffmpeg needs no url - BtbN's zip brings a `LICENSE.txt` for the exact build (extracted in `__installOne`)
    static URL_YTDLP_LICENSE     := "https://raw.githubusercontent.com/yt-dlp/yt-dlp/master/LICENSE"
    static URL_YTDLP_THIRD_PARTY := "https://raw.githubusercontent.com/yt-dlp/yt-dlp/master/THIRD_PARTY_LICENSES.txt"
    static URL_DENO_LICENSE := "https://raw.githubusercontent.com/denoland/deno/main/LICENSE.md"
    ;// BtbN's gpl builds ship ffmpeg's COPYING.GPLv3 as the zip's `LICENSE.txt` (their build.sh copies `COPYING.GPLv3`), so this is the same text - used to backfill installs from before the licenses folder existed
    static URL_FFMPEG_LICENSE := "https://raw.githubusercontent.com/FFmpeg/FFmpeg/master/COPYING.GPLv3"
    static PROG := "download:PROG|%(info.playlist_index)s|%(info.n_entries)s|%(info.format_id)s|%(progress._percent_str)s|%(progress.speed)s"
    static UNINSTALL_KEY := "HKCU\Software\Microsoft\Windows\CurrentVersion\Uninstall\MultiDownload"

    __New() {
        this.installDir := EnvGet("LOCALAPPDATA") "\Programs\mult-dl"
        this.binDir     := this.installDir "\bin"
        this.licenseDir := this.installDir "\licenses"
        this.exeName    := "mult-dl.exe"
        this.requiredFilesDir := this.installDir "\data" ;// settings & logs

        for arg in A_Args {
            if arg = "/uninstall" {
                this.__uninstallWindow()
                return
            }
        }
        ;// a compiled copy that isn't the installed one offers to install itself first
        if A_IsCompiled && RTrim(A_ScriptDir, "\") != this.installDir {
            this.__installWindow()
            return
        }
        if A_IsCompiled
            this.__refreshUninstallEntry()

        ;// its own copies of yt-dlp / deno / ffmpeg / ffprobe come first on the PATH, for this process and everything it starts
        DirCreate(this.binDir)
        DirCreate(this.requiredFilesDir)
        this.__moveOldSettings()
        EnvSet("PATH", this.binDir ";" EnvGet("PATH"))
        EnvSet("NO_COLOR", "1") ;// deno (and others) otherwise colour their output with escape codes

        checkClipboard := isURL(A_Clipboard) ? A_Clipboard : ""
        defaulDlFodler := RegRead("HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Explorer\Shell Folders", "{374DE290-123F-4565-9164-39C4925E467B}", EnvGet("USERPROFILE") "\Downloads") "\tomshi"
        saved := this.__setting("defaultDLLocation", defaulDlFodler)
        this.getFile := DirExist(saved) ? saved : defaulDlFodler
        this.devOn := this.__setting("devBranch", "1") = "1"
        defCookies := this.__setting("useCookies", "1")

        this.logFile := this.requiredFilesDir "\last-download.log"
        ;// off unless the user turned it on (no default file is written, it is saved when the box is toggled)
        this.logOn := FileExist(this.requiredFilesDir "\enableLogging") ? (Trim(FileRead(this.requiredFilesDir "\enableLogging")) = "1") : false

        this.__createShells()
        t1 := A_TickCount
        this.__buildWindow(checkClipboard, defCookies)
        this.__log("app", "startup: window " (A_TickCount - t1) "ms")
        ;// the tools are checked / updated once the window is on screen, so it appears as quickly as possible
        SetTimer(this.__runUpdateCheck.Bind(this, false), -50)
    }

    /** earlier versions kept their files in `Documents\tomshi\multDL`, bring them across once. (`Documents\tomshi` itself is left alone) */
    __moveOldSettings() {
        old := A_MyDocuments "\tomshi\multDL"
        if !DirExist(old)
            return
        for name in ["defaultDLLocation", "devBranch", "useCookies", "enableLogging", "ffmpegStamp", "last-download.log"] {
            if !FileExist(old "\" name)
                continue
            try {
                if FileExist(this.requiredFilesDir "\" name)
                    FileDelete(old "\" name) ;// the new location already has its own
                else
                    FileMove(old "\" name, this.requiredFilesDir "\" name)
            }
        }
        try DirDelete(old) ;// only succeeds if nothing else is in there
    }

    ;==================================================================================================================================
    ;//! THE COMMAND LINES
    ;==================================================================================================================================

    /** one persistent command line each for yt-dlp, ffmpeg and ffprobe, and one (`App`) for everything else. Each logs to its own console tab */
    __createShells() {
        for spec in [["ytdlp", "yt-dlp"], ["ffmpeg", "ffmpeg"], ["ffprobe", "ffprobe"], ["app", "App"]] {
            sh := PersistShell(spec[2], this.installDir)
            sh.key := spec[1]
            sh.exe := spec[2]
            sh.logFn    := this.__log.Bind(this, spec[1])
            sh.abortFn  := () => this.stopped
            sh.pausedFn := () => this.paused
            this.sh[spec[1]] := sh
        }
        ;// from now on `cmd.result()` hands yt-dlp / ffmpeg / ffprobe commands to these (so the `ytdlp` & `ffmpeg` classes use them too)
        cmd.router := this.__route.Bind(this)
    }

    /** the hook behind `cmd.result()`: a yt-dlp / ffmpeg / ffprobe command is run on the matching command line. Anything else (or a busy command line) is declined */
    __route(command, returnObj, workingDir, timeout) {
        if !RegExMatch(command, 'i)^\s*"?(?:[^"\s]*\\)?(yt-dlp|ffmpeg|ffprobe)(?:\.exe)?"?(?:\s|$)', &m)
            return ""
        key := (StrLower(m[1]) = "yt-dlp") ? "ytdlp" : StrLower(m[1])
        if !this.sh.Has(key) || this.sh[key].busy
            return ""
        if workingDir != ""
            command := 'cd /d "' workingDir '" && ' command
        r := this.sh[key].Run(command)
        text := Trim(r.out, " `t`r`n")
        return {value: returnObj ? {response: text, StdOut: text, StdErr: "", ExitCode: r.exitCode, TimedOut: false} : text}
    }

    requiredFilesDir := ""
    installDir := ""
    binDir := ""
    licenseDir := ""
    exeName := ""
    getFile := ""
    sh := Map()           ;// the persistent command lines: ytdlp, ffmpeg, ffprobe, app
    ffStats := Map()      ;// the latest values of ffmpeg's progress block
    setupBusy := false    ;// the tools are being downloaded for the first time
    g := unset
    tabs := unset
    devOn := true         ;// check the dev branch for exe updates
    newVer := ""          ;// set when a newer mult-dl.exe was found
    newBranch := ""
    checking := false
    partActive := false   ;// a `Part` download is running
    jobState := {pct: 0, label: "", kind: "dl"}
    noticeFn := 0         ;// the timer that hides the info bar
    logOn := false        ;// `Enable logging` - nothing is logged (console tabs or file) unless this is on
    logFile := ""
    listURL := unset
    tc := Map()           ;// the timecode number boxes

    items := []           ;// the multi list: {title, url, status}
    downloading := false
    paused  := false
    stopped := false
    stopAll := false
    curRow := 0

    /** gives a window its real (taskbar) icon. AxGui's `Icon` option only draws the picture in its own title bar. When compiled the exe's own icon is used */
    static __winIcon(hwnd) {
        if A_IsCompiled
            return
        try f := ptf.Icons "\multDL.ico"
        catch
            return
        if !FileExist(f)
            return
        for spec in [[1, 11, 12], [0, 49, 50]] {   ; ICON_BIG (SM_CXICON), ICON_SMALL (SM_CXSMICON)
            cx := DllCall("GetSystemMetrics", "Int", spec[2]), cy := DllCall("GetSystemMetrics", "Int", spec[3])
            if h := DllCall("LoadImageW", "Ptr", 0, "Str", f, "UInt", 1, "Int", cx, "Int", cy, "UInt", 0x10, "Ptr")   ; IMAGE_ICON, LR_LOADFROMFILE
                SendMessage(0x80, spec[1], h,, "ahk_id " hwnd)                                                              ; WM_SETICON
        }
    }

    ;==================================================================================================================================
    ;//! INSTALLING / UNINSTALLING
    ;==================================================================================================================================

    /** the window used to install and to uninstall. `action` is called with the window and the tick box */
    __setupWindow(width, height, text, boxName, boxText, btnOpts, btnText, action) {
        pg := AxGui({
            Title: setupTitle,
            Width: width, Height: height, MinWidth: 400, MinHeight: 150,
            Css: "#content{margin:0;padding:12px 16px 16px 16px}.ax-line{justify-content:center;text-align:center}.ax-line .check{margin-right:0}",
            Theme: "system",
            Resizable: false, MaximizeBox: false,
            EscapeCloses: true,
            AutoRestart: false
        })
        pg.AddText('Fill Style="white-space:pre-line;text-align:center;"', text)
        box := pg.AddCheckBox(boxName, boxText)
        pg.AddButton(btnOpts, btnText).OnEvent("Click", (*) => SetTimer(action.Bind(pg, box), -1))
        pg.AddButton("x+8 w100", "Cancel").OnEvent("Click", (*) => pg.Close(true))
        pg.Show()
        pg.WaitReady()
        this.__noFocusRing(pg)
        multiDL.__winIcon(pg.Gui.Hwnd)
        ;// the sound Windows plays when a program asks to be installed (follows the user's sound scheme)
        DllCall("winmm\PlaySoundW", "Str", "WindowsUAC", "Ptr", 0, "UInt", 0x10003)   ; SND_ALIAS | SND_ASYNC | SND_NODEFAULT
    }

    /** a compiled copy that isn't running from the install folder offers to install itself there */
    __installWindow() {
        existing := FileExist(this.installDir "\" this.exeName)
        this.__setupWindow(500, 260, "mult-dl " (existing ? "is already installed. This will update it" : "isn't installed yet. This will install it") " in:`n" this.installDir "`n`nIt keeps its own copies of yt-dlp, deno and ffmpeg (downloaded the first time it opens) and keeps them up to date by itself, so nothing else needs to be installed."
            , "vdesk", "Create a desktop shortcut", "Accent w140", existing ? "Update" : "Install", this.__doInstall.Bind(this))
    }

    __doInstall(pg, deskBox) {
        target := this.installDir "\" this.exeName
        try {
            DirCreate(this.installDir)
            FileCopy(A_ScriptFullPath, target, true)
            FileCreateShortcut(target, A_Programs "\mult-dl.lnk", this.installDir, "", "Download videos with yt-dlp", target)
            if deskBox.Value = 1
                FileCreateShortcut(target, A_Desktop "\mult-dl.lnk", this.installDir, "", "Download videos with yt-dlp", target)
            this.__registerUninstall(target)
        } catch as err {
            pg.Alert("The install failed:`n" err.Message, setupTitle)
            return
        }
        pg.Hide() ;// so the copy that is about to start doesn't see this window and close itself
        Run('"' target '"', this.installDir)
        ExitApp()
    }

    /** adds mult-dl to "Installed apps" in Windows settings */
    __registerUninstall(target) {
        key := multiDL.UNINSTALL_KEY
        RegWrite("mult-dl", "REG_SZ", key, "DisplayName")
        RegWrite("Tomshi", "REG_SZ", key, "Publisher")
        RegWrite(currentVer, "REG_SZ", key, "DisplayVersion")
        RegWrite(this.installDir, "REG_SZ", key, "InstallLocation")
        RegWrite(target, "REG_SZ", key, "DisplayIcon")
        RegWrite('"' target '" /uninstall', "REG_SZ", key, "UninstallString")
        RegWrite(1, "REG_DWORD", key, "NoModify")
        RegWrite(1, "REG_DWORD", key, "NoRepair")
    }

    /** keeps the version shown in "Installed apps" right after an update */
    __refreshUninstallEntry() {
        try {
            if RegRead(multiDL.UNINSTALL_KEY, "DisplayVersion", "") = currentVer
                return
        }
        try this.__registerUninstall(A_ScriptFullPath)
    }

    __uninstallWindow() {
        this.__setupWindow(480, 200, "This removes mult-dl and the copies of yt-dlp, deno and ffmpeg it downloaded.`nYour downloaded videos are not touched."
            , "vdel", "Also delete my settings", "Danger w140", "Uninstall", this.__doUninstall.Bind(this))
    }

    __doUninstall(pg, delBox) {
        ;// look for *another* process of the installed exe (window titles can't be used, this window's contains the program's name)
        for hwnd in WinGetList("ahk_exe " this.installDir "\" this.exeName) {
            if WinGetPID(hwnd) != ProcessExist() {
                pg.Alert("Please close mult-dl first.", setupTitle)
                return
            }
        }
        try FileDelete(A_Programs "\mult-dl.lnk")
        try FileDelete(A_Desktop "\mult-dl.lnk")
        try RegDeleteKey(multiDL.UNINSTALL_KEY)
        ;// this exe is in the folder being deleted, so it has to wait until it has exited
        dir := this.installDir
        if delBox.Value = 1
            remove := 'rmdir /s /q "' dir '"'
        else ;// everything except `data\`, so a later install finds the settings again
            remove := 'rmdir /s /q "' dir '\bin" & rmdir /s /q "' dir '\licenses" & rmdir /s /q "' dir '\tmp" & rmdir /s /q "' dir '\run" & del /q "' dir '\' this.exeName '" "' dir '\update.exe"'
        ;// run from the temp folder, a folder can't be removed while it is a process's working directory
        Run(A_ComSpec ' /c ping 127.0.0.1 -n 3 >nul & ' remove, A_Temp, "Hide")
        ExitApp()
    }

    /** the main window */
    __buildWindow(checkClipboard, defCookies) {
        g := this.g := AxGui({
            Title: A_ScriptName,
            Icon: (!A_IsCompiled && FileExist(ptf.Icons "\multDL.ico")) ? ptf.Icons "\multDL.ico" : "auto",
            Width: 680, Height: 700,
            Theme: "system",
            Resizable: false, MaximizeBox: false,
            AutoRestart: false,
            Css: "*:focus{outline:none !important}"
               . ".tabs > .tab:last-child{margin-left:auto}"
               . "#notice{position:fixed;left:12px;right:12px;margin:0;z-index:60;box-shadow:0 4px 16px rgba(0,0,0,.4)}"
               . ".dl-row{display:flex;align-items:center;padding:6px 8px;border-radius:6px}"
               . ".dl-row:hover{background:rgba(128,128,128,.14)}"
               . ".dl-row .check{flex:none;margin-right:10px}"
               . ".dl-main{flex:1;min-width:0}"
               . ".dl-title{white-space:nowrap;overflow:hidden;text-overflow:ellipsis;margin-bottom:4px}"
               . ".dl-bar{position:relative;height:18px;border-radius:4px;background:rgba(128,128,128,.28);overflow:hidden}"
               . ".dl-fill{position:absolute;left:0;top:0;bottom:0;width:0;background:#50c850}"
               . ".dl-lbl{position:relative;text-align:center;font-size:12px;line-height:18px}"
               . ".dl-empty{opacity:.6;padding:18px;text-align:center}"
               . "#axTip{white-space:pre-wrap;word-break:break-all;max-width:460px}"
               . "#contabs > .tab:last-child{margin-left:0}"
        })
        this.noticeFn := () => this.g.El("notice").style.display := "none"

        ;// status bar: download path, update controls & version
        g.AddStatusBar([
            {Id: "dir",    Text: "Download path: " this.__cullDirectory(this.getFile), Icon: "E838", Grow: true, Tip: "Open the download folder:", Click: (*) => Run(this.getFile)},
            {Id: "change", Text: "Change", Icon: "E70F", Width: 90, Tip: "Change the download folder", Click: (*) => this.__changeDlDir()},
            {Id: "branch", Text: "Branch: " (this.devOn ? "dev" : "main"), Icon: "E943", Width: 120, Tip: "Which branch to check for new versions of mult-dl.exe", Click: (*) => this.__toggleBranch()},
            {Id: "upd",    Text: "Check for updates", Icon: "E895", Width: 170, Click: (*) => this.__updateClick()},
            {Id: "ver",    Text: "v" currentVer, Width: 90, Dim: true}
        ])

        this.tabs := g.AddTab("vtabs", ["Multi", "Part", "Console"])

        ;// multi
        ;// ================================================================
        this.tabs.UseTab(1)
        this.listURL := g.AddEdit('vlistURL w480 Placeholder="Paste a URL (or several, separated by commas)"', checkClipboard)
        g.AddButton("x+8 w80", "Add").OnEvent("Click", (*) => SetTimer(this.__addListURL.Bind(this), -1))
        this.listURL.OnEvent("KeyUp", (ctl, ev, *) => (ev.keyCode = 13) ? SetTimer(this.__addListURL.Bind(this), -1) : 0)
        this.selAll := g.AddCheckBox("vselAll", "Select all")
        this.selAll.OnChange((c, v, *) => this.__setAllChecks(v = 1))
        g.AddButton("x+16 w150", "Remove selected").OnEvent("Click", (*) => this.__removeChecked())
        g.AddHtml('vdllist Fill h250 Style="overflow-y:auto;border:1px solid rgba(128,128,128,.35);border-radius:6px;padding:4px;"')
        g.On("contextmenu", "dllist", this.__listContext.Bind(this))
        g.On("dblclick", "dllist", this.__listDblClick.Bind(this))

        this.btnDL    := g.AddButton("vDL Accent w190", "Download Video")
        this.btnAud   := g.AddButton("vAud x+8 w190", "Download Audio")
        this.btnThumb := g.AddButton("vthumb x+8 w190", "Download Thumbnail")
        this.btnDL.OnEvent("Click",    (*) => SetTimer(this.__download.Bind(this, "vid"), -1))
        this.btnAud.OnEvent("Click",   (*) => SetTimer(this.__download.Bind(this, "aud"), -1))
        this.btnThumb.OnEvent("Click", (*) => SetTimer(this.__download.Bind(this, "thumb"), -1))
        this.deprio    := g.AddCheckBox("vdeprioritise", "Avoid reencode (may result in lower quality)")
        this.dlPlay    := g.AddCheckBox("vdlPlay_multi", "Download Playlist")
        this.cookiesM  := g.AddCheckBox("vcookies_multi" (defCookies = "1" ? " Checked" : ""), "Use cookies (firefox)")
        this.cookiesM.OnEvent("Click", (ctrl, *) => this.__saveSetting("useCookies", ctrl.Value))
        this.logM := g.AddCheckBox("vlog_multi" (this.logOn ? " Checked" : ""), "Enable logging")
        this.logM.OnEvent("Click", (ctrl, *) => this.__setLogging(ctrl.Value = 1))
        ;// ================================================================

        ;// Part
        ;// ================================================================
        this.tabs.UseTab(2)
        g.AddText("Fill Caption", "Please provide the timecode that all content you wish to download sits within.")
        this.partURL  := g.AddEdit('vpartURL w480 Placeholder="URL"', checkClipboard)
        this.custFile := g.AddEdit('vcustFilePart w480 Placeholder="Custom filename (optional)"')
        for n, label in ["Start", "End"] {
            g.AddRow("Icon=E916", label " timecode", "Hours, minutes, seconds")
            this.tc["H" n] := g.AddNumber('vH' n ' w90 Min=0 Max=11 Step=1 Suffix=" h"', 0)
            this.tc["M" n] := g.AddNumber('vM' n ' x+8 w90 Min=0 Max=59 Step=1 Suffix=" m"', 0)
            this.tc["S" n] := g.AddNumber('vS' n ' x+8 w90 Min=0 Max=59 Step=1 Suffix=" s"', 0)
            this.tabs.UseTab(2) ;// `g.Use()` would leave the tab and put everything after it on the main page
        }
        for k, ctl in this.tc
            ctl.OnChange(this.__pad.Bind(this))
        this.btnDLpart  := g.AddButton('vDL_part Accent w190 Style="margin-top:4px;"', "Download Video")
        this.btnAudPart := g.AddButton('vAud_part x+8 w190 Style="margin-top:4px;"', "Download Audio")
        this.btnDLpart.OnEvent("Click",  (*) => SetTimer(this.__download.Bind(this, "vid"), -1))
        this.btnAudPart.OnEvent("Click", (*) => SetTimer(this.__download.Bind(this, "aud"), -1))
        this.btnPausePart := g.AddButton('vpPause x+8 w95 Style="margin-top:14px;"', "Pause")
        this.btnStopPart  := g.AddButton('vpStop x+8 w95 Style="margin-top:14px;"', "Stop")
        this.btnPausePart.OnEvent("Click", (*) => this.__pauseToggle())
        this.btnStopPart.OnEvent("Click",  (*) => this.__stop(false))
        this.deprioPart := g.AddCheckBox("vdeprioritise_part", "Avoid reencode (may result in lower quality)")
        this.cookiesP   := g.AddCheckBox("vcookies_part" (defCookies = "1" ? " Checked" : ""), "Use cookies (firefox)")
        this.cookiesP.OnEvent("Click", (ctrl, *) => this.__saveSetting("useCookies", ctrl.Value))
        this.logP := g.AddCheckBox("vlog_part" (this.logOn ? " Checked" : ""), "Enable logging")
        this.logP.OnEvent("Click", (ctrl, *) => this.__setLogging(ctrl.Value = 1))
        ;// ================================================================

        ;// Console (sits on the right of the tab strip)
        ;// ================================================================
        this.tabs.UseTab(3)
        g.AddText("Fill Caption", "Commands and their output appear here while `"Enable logging`" is ticked (on the Multi and Part tabs). Each command line has its own tab.")
        this.conTabs := g.AddTab("vcontabs", ["yt-dlp", "ffmpeg", "ffprobe", "App"])
        for i, key in ["ytdlp", "ffmpeg", "ffprobe", "app"] {
            this.conTabs.UseTab(i)
            g.AddConsole("vcon_" key " Fill h300")
        }
        this.tabs.UseTab(3)
        g.AddButton("vconCopy w100", "Copy all").OnEvent("Click", (*) => this.__copyConsole())
        g.AddButton("vconClear x+8 w100", "Clear").OnEvent("Click", (*) => this.__clearConsole())
        ;// ================================================================
        this.tabs.UseTab()

        ;// the progress bar for `Part` downloads (hidden until one starts)
        g.AddHtml('vjob Fill Style="display:none;margin-top:8px;"', '<div class="dl-bar" style="height:22px"><div class="dl-fill" id="job_fill"></div><div class="dl-lbl" id="job_lbl" style="line-height:22px"></div></div>')

        ;// one info bar that is reused for every notice. It floats over the bottom of the window (see the `#notice` css), so showing it never moves anything
        g.AddInfoBar('vnotice Title="Notice" Style="display:none;"', "")

        ;// right click in any text field for cut / copy / paste
        for ctl in [this.listURL, this.partURL, this.custFile]
            ctl.ContextMenu(this.__textMenu())
        for k, ctl in this.tc
            ctl.ContextMenu(this.__textMenu())

        g.OnBeforeClose(this.__beforeClose.Bind(this))
        g.Show()
        g.WaitReady()
        this.__addNoticeButton()
        multiDL.__winIcon(g.Gui.Hwnd)
        this.__noFocusRing(this.g)
        for k, ctl in this.tc
            this.__pad(ctl, 0)
        this.btnPausePart.Visible := false
        this.btnStopPart.Visible := false
        this.__renderList()
        this.__dirTip()
        OnExit((*) => this.__killDownloads())
    }

    /** nothing but text boxes keeps focus, so nothing can draw a focus frame, whatever draws it */
    __noFocusRing(win) {
        try win.Doc.parentWindow.execScript("
        (
            document.addEventListener('focusin', function (e) {
                var t = e.target || e.srcElement;
                if (!t || !t.tagName) return;
                var n = t.tagName.toUpperCase();
                if (n == 'TEXTAREA' || n == 'SELECT') return;
                if (n == 'INPUT' && /^(text|number|search|password|email|url|tel)$/i.test(t.type || 'text')) return;
                if (t.blur) t.blur();
            }, true);
        )", "JavaScript")
    }

    /** shows a timecode box as `01` instead of `1` */
    __pad(ctl, value, *) {
        try ctl._Input().value := Format("{:02}", Integer(value || 0))
    }

    /** the cut / copy / paste menu used by every text field */
    __textMenu() {
        return [
            {Label: "Cut",        Click: (el, ev) => this.__clip(el, "cut")},
            {Label: "Copy",       Click: (el, ev) => this.__clip(el, "copy")},
            {Label: "Paste",      Click: (el, ev) => this.__clip(el, "paste")},
            "-",
            {Label: "Select all", Click: (el, ev) => this.__clip(el, "all")}
        ]
    }

    __clip(el, action) {
        try {
            if el.tagName != "INPUT"
                el := el.querySelector("input")
            v := el.value, s := el.selectionStart, e := el.selectionEnd
            switch action {
                case "copy":
                    if e > s
                        A_Clipboard := SubStr(v, s + 1, e - s)
                case "cut":
                    if e > s {
                        A_Clipboard := SubStr(v, s + 1, e - s)
                        el.value := SubStr(v, 1, s) SubStr(v, e + 1)
                        el.setSelectionRange(s, s)
                    }
                case "paste":
                    clip := RegExReplace(A_Clipboard, "[\r\n]+", " ")
                    el.value := SubStr(v, 1, s) clip SubStr(v, e + 1)
                    pos := s + StrLen(clip)
                    el.setSelectionRange(pos, pos)
                case "all":
                    el.select()
            }
            el.focus()
        }
    }

    /** puts a (hidden) `Download` button in the info bar, just before its close button */
    __addNoticeButton() {
        try {
            bar := this.g.El("notice")
            btn := this.g.Doc.createElement("span")
            btn.id := "noticeDl"
            btn.className := "btn accent"
            btn.innerText := "Download"
            btn.style.cssText := "display:none;flex:none;margin:0 10px"
            bar.insertBefore(btn, bar.querySelector(".close"))
        }
        this.g.On("click", "noticeDl", (*) => this.__updateClick()) ;// same as clicking the status bar
    }

    /** shows a message in the info bar at the top. kind: info, success, warning or error */
    __notice(kind, title, msg, autoHide := true, download := false) {
        static icons := Map("info", "E946", "success", "E930", "warning", "E7BA", "error", "EA39")
        try {
            bar := this.g.El("notice")
            bar.className := RegExReplace(bar.className, "\b(info|success|warning|error)\b", kind) ;// keep the other classes (`fill` is what makes it span the window)
            bar.querySelector(".ico").innerText := Chr("0x" icons[kind])
            bar.querySelector("b").innerText := title
            bar.querySelector(".ib-msg").innerText := msg
            ;// the library's tint is see-through, which is unreadable when floating over other controls, so use a solid colour
            light := InStr(this.g.Doc.body.className, "theme-light")
            solid := light ? Map("info", "#dcecfa", "success", "#dff3e0", "warning", "#fff4ce", "error", "#fde7e9")
                           : Map("info", "#1c3550", "success", "#1e3a24", "warning", "#4a3a14", "error", "#4a1d1d")
            bar.style.backgroundColor := solid[kind]
            ;// sit just above the status bar
            above := 0
            try above := this.g.Doc.querySelector(".axsb").offsetHeight
            bar.style.bottom := (above + 12) "px"
            this.g.El("noticeDl").style.display := download ? "" : "none" ;// only the "new version" notice has it
            bar.style.display := ""
        }
        ;// hide it again after 5 seconds (a newer notice restarts the countdown). Notices for work that is still going stay up (a period of 0 cancels the timer)
        SetTimer(this.noticeFn, autoHide ? -5000 : 0)
    }

    /** reads a setting, creating it with `fallback` if it doesn't exist yet */
    __setting(name, fallback) {
        file := this.requiredFilesDir "\" name
        if FileExist(file)
            return FileRead(file)
        FileAppend(fallback, file, "UTF-8")
        return fallback
    }

    /** remembers a setting in the `data` folder */
    __saveSetting(name, value) {
        f := FileOpen(this.requiredFilesDir "\" name, "w", "UTF-8")
        f.Write(value)
        f.Close()
    }

    /** shows the update state in the status bar */
    __checking(on) {
        this.checking := on
        this.g.Status("upd", on ? "Checking for updates..." : (this.newVer != "" ? "Update available - click to download" : "Check for updates"))
    }

    /** the download path tooltip: the action, then the whole folder (the status bar text is cut short) */
    __dirTip() {
        try this.g.Tooltip(this.g._sb.Id "_dir", "Open the download folder:`n" this.getFile)
    }

    __toggleBranch() {
        this.devOn := !this.devOn
        this.__saveSetting("devBranch", this.devOn ? 1 : 0)
        this.g.Status("branch", "Branch: " (this.devOn ? "dev" : "main"))
    }

    /** the status bar update part: downloads the new exe if one was found, otherwise checks */
    __updateClick() {
        if this.checking || this.downloading
            return
        if this.newVer != ""
            SetTimer(this.__downloadExeUpdate.Bind(this), -1)
        else
            SetTimer(this.__runUpdateCheck.Bind(this, true), -1)
    }

    /** disables/enables everything that starts a download */
    __lock(on) {
        for ctl in [this.btnDL, this.btnAud, this.btnThumb, this.btnDLpart, this.btnAudPart]
            ctl.Enabled := !on
    }

    /** the progress bar at the bottom of the window (`Part` downloads). kind: dl (green), conv (blue), fail (red) */
    __jobBar(pct, label, kind := "dl") {
        this.jobState := {pct: pct, label: label, kind: kind}
        col := (kind = "conv") ? "#3282e6" : (kind = "fail") ? "#c0504d" : "#50c850"
        if this.paused && kind != "fail"
            col := "#ffc800", label := "Paused - " label
        try {
            this.g.Style("job_fill", "width", pct "%")
            this.g.Style("job_fill", "background", col)
            this.g.Text("job_lbl", label)
        }
    }

    __jobShow(on) {
        try this.g.El("job").style.display := on ? "" : "none"
    }

    /** hides the bar a moment after a download ends (unless another has started) */
    __jobHideLater(ms := 3000) {
        SetTimer(() => (this.partActive ? "" : (this.__jobShow(false), this.__tb(0))), -ms)
    }

    ;==================================================================================================================================
    ;//! LOGGING (everything goes through here, and nothing happens unless `Enable logging` is ticked)
    ;//! every command line has its own console tab: ytdlp, ffmpeg, ffprobe and app
    ;==================================================================================================================================

    __setLogging(on) {
        this.logOn := on
        this.__saveSetting("enableLogging", on ? 1 : 0)
        for ctl in [this.logM, this.logP]
            try ctl.Value := on ? 1 : 0
        if on
            this.__log("app", "Logging enabled. Output is also written to " this.logFile, "in")
    }

    /** starts a fresh log file for the download that is about to run */
    __logStart() {
        if this.logOn
            try FileDelete(this.logFile)
    }

    /**
     * @param {String} tool which command line it came from: `ytdlp`, `ffmpeg`, `ffprobe` or `app`
     * @param {String} text the line
     * @param {String} kind `"in"` for a command that is being run, `"out"` for what came back
     * @param {Boolean} toConsole `false` keeps noisy progress lines out of the console tab (they still go to the file)
     */
    __log(tool, text, kind := "out", toConsole := true) {
        if !this.logOn
            return
        try FileAppend("[" tool "] " text "`n", this.logFile, "UTF-8")
        if toConsole
            this.__console(text, kind, tool)
    }

    /** the end of the "download failed" messages */
    __logHint() {
        return this.logOn ? ". The full output is in " this.logFile : ". Tick 'Enable logging' to capture the full output."
    }

    /** adds a line to a console tab. Progress updates share one line that is rewritten instead of adding a new one each time */
    __console(text, kind, tool := "app") {
        try {
            progress := (kind = "in") ? "" : this.__progressText(text)
            if progress == -1 ;// part of an ffmpeg progress block, it is shown once the block is complete
                return
            if progress != ""
                text := progress
            box := this.g.El("con_" tool)
            stamped := FormatTime(, "HH:mm:ss") "  " text
            if progress != "" {
                last := box.lastChild
                if IsObject(last) && last.className = "prog" {
                    last.innerText := stamped
                    box.scrollTop := box.scrollHeight
                    return
                }
            }
            col := (kind = "in") ? "#60cdff" : RegExMatch(text, "i)\bERROR\b") ? "#ff6b6b" : RegExMatch(text, "i)\bWARNING\b") ? "#ffc800" : ""
            line := this.g.Doc.createElement("div")
            line.innerText := stamped
            if progress != ""
                line.className := "prog"
            if col != ""
                line.style.color := col
            box.appendChild(line)
            while box.childNodes.length > 5000
                box.removeChild(box.firstChild)
            box.scrollTop := box.scrollHeight
        }
    }

    /** the console text for a progress update. `""` if the line isn't one, `-1` if it is a piece of one that isn't complete yet */
    __progressText(line) {
        if RegExMatch(line, "PROG\|[^|]*\|[^|]*\|([^|]*)\|\s*([\d.]+)%\|(\S*)", &m)
            return "downloading " m[2] "%  (format " m[1] ")" (IsNumber(m[3]) ? "  " Format("{:.1f}", m[3] / 1000000) " MB/s" : "")
        if RegExMatch(line, "^#*\s*(\d+(?:\.\d+)?)%\s*$", &m)   ; curl
            return "downloading " m[1] "%"
        if RegExMatch(line, "^(frame|size)=.*\stime=")            ; ffmpeg's usual one line stats
            return line
        ;// ffmpeg's `-progress` output: a block of `key=value` lines that ends with `progress=`
        if !RegExMatch(line, "^(frame|fps|stream_\d+_\d+_q|bitrate|total_size|out_time_us|out_time_ms|out_time|dup_frames|drop_frames|speed|progress)=\s*(.*)$", &m)
            return ""
        this.ffStats[m[1]] := m[2]
        if m[1] != "progress"
            return -1
        stat(k) => this.ffStats.Has(k) ? this.ffStats[k] : "?"
        size := IsNumber(stat("total_size")) ? Format("{:.1f} MB", stat("total_size") / 1048576) : "?"
        return "encoding: frame " stat("frame") "  " stat("fps") " fps  time " SubStr(stat("out_time"), 1, 11) "  size " size "  speed " stat("speed")
    }

    /** which console tab is showing */
    __activeConsole() {
        i := 1
        try i := Integer(this.g.Value("contabs"))
        return ["ytdlp", "ffmpeg", "ffprobe", "app"][Min(Max(i, 1), 4)]
    }

    __clearConsole() {
        try this.g.El("con_" this.__activeConsole()).innerHTML := ""
    }

    __copyConsole() {
        try A_Clipboard := this.g.El("con_" this.__activeConsole()).innerText
    }

    __beforeClose(win, why) {
        if !this.downloading
            return false
        msg := "A download is in progress. Closing will cancel it.`n`nExit anyway?"
        try exitAnyway := this.g.Confirm(msg, "Cancel downloads?")
        catch
            exitAnyway := (MsgBox(msg, "Cancel downloads?", "0x4 0x30 0x1000") = "Yes")
        if !exitAnyway
            return true ;// keeps the window open
        this.__killDownloads()
        return false
    }

    ;==================================================================================================================================
    ;//! THE DOWNLOAD LIST
    ;==================================================================================================================================

    /** remembers which boxes are ticked, so a redraw doesn't lose them */
    __syncChecks() {
        try {
            for cb in this.__checkBoxes() {
                i := Integer(AxWindow._Attr(cb, "data-i"))
                if i <= this.items.Length
                    this.items[i].checked := cb.checked ? true : false
            }
        }
    }

    __checkBoxes() {
        out := []
        all := this.g.El("dllist").querySelectorAll("input[type=checkbox]")
        loop all.length
            out.Push(all.item(A_Index - 1))
        return out
    }

    __setAllChecks(on) {
        try {
            for cb in this.__checkBoxes()
                cb.checked := on
        }
        this.__syncChecks()
    }

    /** removes every ticked row (rows already downloading or finished in this run are left alone) */
    __removeChecked() {
        this.__syncChecks()
        loop (n := this.items.Length) {
            i := n - A_Index + 1
            if this.items[i].checked && !(this.downloading && i <= this.curRow)
                this.items.RemoveAt(i)
        }
        this.selAll.Value := 0
        try this.selAll.El.querySelector("input").checked := false
        this.__renderList(false)
    }

    /** (re)draws the whole list. Use `__refreshRow()` for progress updates */
    __renderList(sync := true) {
        ;// `sync` reads the ticks from the page before it is redrawn. After rows were removed the page is stale (its numbers no longer match `items`), so those callers sync first and pass `false`
        if sync
            this.__syncChecks()
        html := ""
        if this.items.Length = 0
            html := '<div class="dl-empty">Nothing queued - add a URL above</div>'
        for i, it in this.items {
            html .= '<div class="dl-row" data-i="' i '">'
                  . '<label class="check" data-role="check"><input type="checkbox" data-i="' i '"' (it.checked ? " checked" : "") '><span class="box"></span></label>'
                  . '<div class="dl-main"><div class="dl-title">' AxTags.E(it.title) '</div>'
                  . '<div class="dl-bar"><div class="dl-fill" id="dl' i '_fill"></div><div class="dl-lbl" id="dl' i '_lbl"></div></div></div></div>'
        }
        this.g.Html("dllist", html)
        this.__dirTip()
        loop this.items.Length
            this.__refreshRow(A_Index)
    }

    /** works out how the bar for a row should look from its status text */
    __barInfo(row) {
        st := this.items[row].status
        pct := 0, col := "#50c850", label := st
        if IsInteger(st) {
            pct := Integer(st), label := pct "%"
        } else if RegExMatch(st, "^D(\d+)\|(.*)$", &m) {
            pct := Integer(m[1]), label := pct "%" (m[2] != "" ? "  " m[2] " MB/s" : "")
        } else if RegExMatch(st, "^E(\d+)\|(.*)$", &m) {
            pct := Integer(m[1]), col := "#3282e6", label := m[2] " " pct "%"
        } else if st = "failed" {
            pct := 100, col := "#c0504d"
        }
        if this.paused && pct < 100 && row = this.curRow
            col := "#ffc800", label := "Paused " pct "%"
        return {pct: pct, col: col, label: label}
    }

    __refreshRow(row) {
        if row > this.items.Length
            return
        b := this.__barInfo(row)
        try {
            this.g.Style("dl" row "_fill", "width", b.pct "%")
            this.g.Style("dl" row "_fill", "background", b.col)
            this.g.Text("dl" row "_lbl", b.label)
        }
    }

    __status(row, text) {
        this.items[row].status := text
        this.__refreshRow(row)
    }

    __rowFromEvent(ev) {
        try el := ev.srcElement
        catch
            return 0
        loop 8 {
            try {
                i := AxWindow._Attr(el, "data-i")
                if i != ""
                    return Integer(i)
                el := el.parentNode
            } catch
                return 0
        }
        return 0
    }

    __listContext(el, ev) {
        row := this.__rowFromEvent(ev)
        if !row
            return
        busy := this.downloading
        this.g.ShowMenu([
            {Label: "Remove", Disabled: (busy && row <= this.curRow), Click: (*) => this.__removeRow(row)},
            {Label: "Remove selected", Click: (*) => this.__removeChecked()},
            {Label: "Reset", Disabled: this.items[row].status != "stopped", Click: (*) => this.__resetRow(row)},
            "-",
            {Label: this.paused ? "Resume" : "Pause", Disabled: !busy, Click: (*) => this.__pauseToggle()},
            {Label: "Stop", Disabled: !busy, Click: (*) => this.__stop(false)},
            {Label: "Stop All", Disabled: !busy, Click: (*) => this.__stop(true)}
        ], ev.clientX, ev.clientY)
    }

    /** double click a title to rename it (the title is used as the filename) */
    __listDblClick(el, ev) {
        row := this.__rowFromEvent(ev)
        if !row || (this.downloading && row <= this.curRow)
            return
        try {
            ;// double clicking the tick box shouldn't open the rename prompt
            if ev.srcElement.tagName = "INPUT" || InStr(ev.srcElement.className, "box") || InStr(ev.srcElement.className, "check")
                return
        }
        item := this.items[row] ;// hold the item itself, rows can move while the prompt is open
        newTitle := Trim(this.g.Prompt("Title (used as the filename)", "Rename", item.title))
        if newTitle = ""
            return
        item.title := newTitle
        this.__renderList()
    }

    /**
     * puts a stopped row back in the queue. If a run is going and has already passed it, it moves to the end of the list so it still gets downloaded
     */
    __resetRow(row) {
        if row > this.items.Length || this.items[row].status != "stopped"
            return
        this.__syncChecks()
        if this.downloading && row <= this.curRow {
            item := this.items.RemoveAt(row)
            item.status := "queued"
            this.items.Push(item)
            this.curRow -= 1 ;// everything after it moved up one, don't skip the next item
        } else
            this.items[row].status := this.downloading ? "queued" : ""
        this.__renderList(false)
    }

    __removeRow(row) {
        if row > this.items.Length || (this.downloading && row <= this.curRow)
            return
        this.__syncChecks()
        this.items.RemoveAt(row)
        this.__renderList(false)
    }

    __pauseToggle() {
        if !this.downloading
            return
        this.paused := !this.paused
        this.__ctl(this.paused ? "pause" : "resume")
        loop this.items.Length
            this.__refreshRow(A_Index)
        if this.partActive {
            this.__jobBar(this.jobState.pct, this.jobState.label, this.jobState.kind)
            this.btnPausePart.Text := this.paused ? "Resume" : "Pause"
        }
        this.__tb(this.paused ? 8 : 2, "")
    }

    __stop(all) {
        if !this.downloading
            return
        if all
            this.stopAll := true
        this.stopped := true
        this.paused := false
        this.__ctl("stop")
        ;// clear the yellow "paused" look straight away, there may be nothing running that would ever replace it
        this.__tb(0)
        loop this.items.Length
            this.__refreshRow(A_Index)
    }

    __changeDlDir(*) {
        if this.downloading
            return false
        if !newFile := this.g.SelectFolder("Select download location", this.getFile)
            return false
        this.getFile := newFile
        this.g.Status("dir", "Download path: " this.__cullDirectory(this.getFile))
        this.__dirTip()
        this.__saveSetting("defaultDLLocation", this.getFile)
    }

    __addListURL(*) {
        text := Trim(this.listURL.Value)
        if text = "" || !this.listURL.Enabled ;// disabled = already adding
            return
        yt := ytdlp()
        yt.doAlert := false
        added := 0, pending := []
        for v in StrSplit(text, ",", " `t") {
            v := Trim(v, '"')
            if isURL(v) {
                this.__addRow(v)
                pending.Push(this.items[this.items.Length]) ;// hold the item itself, rows can move while the titles are being fetched
                added++
            }
        }
        if !added {
            this.g.Alert("Value is not a valid URL string", A_ScriptName)
            return
        }
        this.__renderList() ;// the rows go up with their urls, the titles come in behind them
        this.listURL.Value := ""
        this.g.Focus("listURL")
        this.listURL.Enabled := false ;// `__getTitle` is synchronous, so hold off any further adds until it's done
        SetTimer(this.__fillTitles.Bind(this, pending, yt), -50)
    }

    /** fills the titles for the rows `__addListURL` queued. Deferred so the list isn't held up by one oembed lookup per url */
    __fillTitles(pending, yt) {
        try {
            for it in pending {
                title := ""
                try title := Trim(yt.__getTitle(it.url), " `t`r`n")
                if title != "" && it.title = it.url ;// don't step on a title that was renamed while we were fetching
                    it.title := title
            }
        } finally {
            this.__renderList()
            this.listURL.Enabled := true
        }
    }

    /** adds a row for the url - `__fillTitles` swaps in the video title once it arrives */
    __addRow(url) {
        this.items.Push({title: url, url: url, status: this.downloading ? "queued" : "", checked: false})
    }

    __cullDirectory(path) => StrLen(path) > 37 ? SubStr(path, 1, 3) ".." SubStr(path, InStr(path, "\",, -1, -1)) : path

    ;==================================================================================================================================
    ;//! DOWNLOADING
    ;==================================================================================================================================

    __download(vidOrAud, *) {
        if this.checking || this.setupBusy || this.downloading
            return
        if !this.listURL.Enabled {
            this.__notice("info", "One moment.", "Still fetching titles, try again when they appear.")
            return
        }
        ;// the timecode boxes of row `n` (1 = start, 2 = end) as seconds, and seconds back to `hh:mm:ss`
        secs(n) => Integer(this.tc["H" n].Value || 0) * 3600 + Integer(this.tc["M" n].Value || 0) * 60 + Integer(this.tc["S" n].Value || 0)
        stamp(s) => Format("{:02}:{:02}:{:02}", s // 3600, Mod(s // 60, 60), Mod(s, 60))
        yt := ytdlp()
        yt.doAlert := false ;// no "yt-dlp process has completed" popup, the window shows progress and a notice itself
        try {
            this.__lock(true)
            this.stopped := false, this.stopAll := false, this.paused := false
            tab := this.g.Value("tabs")
            ck := ((tab = 1 ? this.cookiesM : this.cookiesP).Value = 1) ? ["--cookies-from-browser", "firefox"] : []
            switch tab {
                case 1: ;// multi
                    if !this.items.Length
                        return
                    this.downloading := true
                    this.__logStart()
                    this.__tb(2)
                    for queued in this.items
                        queued.status := "queued"
                    this.__renderList()
                    this.curRow := 1
                    while this.curRow <= this.items.Length {
                        if this.stopAll
                            this.__status(this.curRow, "stopped")
                        else {
                            item := this.items[this.curRow]
                            this.__multiDownload(item.url, item.title, vidOrAud, ck, this.dlPlay.Value = 1, yt)
                            ;// reduce the risk of youtube thinking you're a bot. After a stopped download only wait a moment
                            ticks := this.stopped ? 15 : Random(18, 26) * 5   ; 200ms each
                            this.stopped := false
                            while ticks > 0 && !this.stopAll && this.curRow < this.items.Length {
                                if Mod(ticks, 5) = 0
                                    this.__status(this.curRow + 1, "starting in " ticks // 5 "s")
                                Sleep(200)
                                ticks--
                            }
                        }
                        this.curRow++
                    }
                    this.curRow := 0
                    ;// remove finished rows, leave failed ones visible
                    this.__syncChecks()
                    loop (n := this.items.Length) {
                        if this.items[n - A_Index + 1].status = "100"
                            this.items.RemoveAt(n - A_Index + 1)
                    }
                    this.__renderList(false)
                    anyFailed := false
                    for it in this.items {
                        if it.status = "failed"
                            anyFailed := true
                    }
                    this.__tb(anyFailed ? 4 : 0, 100)   ; red if any failed, else clear (stopped rows don't count)
                case 2: ;// part
                    startSec := secs(1), endSec := secs(2)
                    if (!startSec && !endSec) || this.partURL.Value = ""
                        return
                    if endSec <= startSec {
                        this.g.Alert("The end timecode needs to be after the start timecode", A_ScriptName)
                        return
                    }
                    this.downloading := true
                    this.partActive := true
                    this.__logStart()
                    runBtn := (vidOrAud = "vid") ? this.btnDLpart : this.btnAudPart
                    runBtn.Text := "Downloading..."
                    this.btnPausePart.Text := "Pause"
                    this.btnPausePart.Visible := true
                    this.btnStopPart.Visible := true
                    this.__jobShow(true)
                    this.__jobBar(0, "Preparing...")
                    this.__tb(1)
                    this.__partDownload(vidOrAud, ck, this.deprioPart.Value = 1, Trim(this.custFile.Value), stamp(startSec) "-" stamp(endSec), endSec - startSec, yt)
            }
        } finally {
            this.downloading := false, this.partActive := false, this.curRow := 0
            this.stopped := false, this.stopAll := false, this.paused := false
            this.btnDLpart.Text := "Download Video"
            this.btnAudPart.Text := "Download Audio"
            this.btnPausePart.Visible := false
            this.btnStopPart.Visible := false
            this.__lock(false)
        }
    }

    ;==================================================================================================================================
    ;//! THE TOOLS (yt-dlp, deno, ffmpeg) AND UPDATES
    ;==================================================================================================================================

    __toolMissing() {
        for f in ["yt-dlp.exe", "deno.exe", "ffmpeg.exe", "ffprobe.exe"] {
            if !FileExist(this.binDir "\" f)
                return true
        }
        return false
    }

    /** downloads a file with curl on the `App` command line, showing its progress in the status bar. Returns whether it worked */
    __fetch(url, dest) {
        try FileDelete(dest)
        shown := -1
        onLine(line) {
            if RegExMatch(line, "(\d+(?:\.\d+)?)%", &m) {
                pct := Min(100, Floor(Float(m[1])))
                if pct != shown {
                    shown := pct
                    try this.g.StatusProgress("upd", pct)
                }
            }
        }
        r := this.sh["app"].Run(Format('curl.exe -L --fail -# -o "{1}" "{2}"', dest, url), onLine)
        try this.g.StatusProgress("upd", "")
        return r.exitCode = 0 && FileExist(dest)
    }

    /** downloads and installs one tool: `"ytdlp"`, `"deno"` or `"ffmpeg"` (which brings ffprobe). Returns whether it worked */
    __installOne(which) {
        tmp := this.installDir "\tmp"
        try DirDelete(tmp, true)
        DirCreate(tmp)
        ok := false
        switch which {
            case "ytdlp":
                if this.__fetch(multiDL.URL_YTDLP, tmp "\yt-dlp.exe") {
                    FileMove(tmp "\yt-dlp.exe", this.binDir "\yt-dlp.exe", true)
                    ok := true
                }
            case "deno":
                if this.__fetch(multiDL.URL_DENO, tmp "\deno.zip") {
                    this.sh["app"].Run(Format('tar.exe -xf "{1}" -C "{2}" deno.exe', tmp "\deno.zip", this.binDir))
                    ok := FileExist(this.binDir "\deno.exe") ? true : false
                }
            case "ffmpeg":
                release := this.__ffmpegRemote()
                if this.__fetch(IsObject(release) ? release.url : multiDL.URL_FFMPEG, tmp "\ffmpeg.zip") {
                    DirCreate(tmp "\ff")
                    ;// only the two programs are needed, not ffplay or the docs (the license file that comes with the build is kept)
                    this.sh["app"].Run(Format('tar.exe -xf "{1}" -C "{2}" "*/bin/ffmpeg.exe" "*/bin/ffprobe.exe" "*/LICENSE.txt"', tmp "\ffmpeg.zip", tmp "\ff"))
                    moved := 0
                    loop files tmp "\ff\*.exe", "R" {
                        if A_LoopFileName = "ffmpeg.exe" || A_LoopFileName = "ffprobe.exe" {
                            FileMove(A_LoopFileFullPath, this.binDir "\" A_LoopFileName, true)
                            moved++
                        }
                    }
                    loop files tmp "\ff\*\LICENSE.txt" {
                        DirCreate(this.licenseDir)
                        FileMove(A_LoopFileFullPath, this.licenseDir "\ffmpeg-LICENSE.txt", true)
                    }
                    if moved = 2 {
                        ;// which release is installed (blank for the development build, so the next check moves to a release)
                        this.__saveSetting("ffmpegStamp", IsObject(release) ? release.series : "")
                        ok := true
                    }
                }
        }
        try DirDelete(tmp, true)
        return ok
    }

    /** installs whatever is missing (the first time the program opens). Returns whether everything is there afterwards */
    __installTools() {
        steps := []
        if !FileExist(this.binDir "\yt-dlp.exe")
            steps.Push(["ytdlp", "yt-dlp"])
        if !FileExist(this.binDir "\deno.exe")
            steps.Push(["deno", "deno"])
        if !FileExist(this.binDir "\ffmpeg.exe") || !FileExist(this.binDir "\ffprobe.exe")
            steps.Push(["ffmpeg", "ffmpeg"])
        for i, step in steps {
            this.__notice("info", "Setting up.", "Downloading " step[2] " (" i "/" steps.Length ")... this only happens once.", false)
            this.g.Status("upd", "Downloading " step[2] "...")
            if !this.__installOne(step[1]) {
                this.__notice("error", "Setup failed.", "Could not download " step[2] ". Check your connection, then click the update button to try again.")
                return false
            }
        }
        this.__notice("success", "Ready.", "yt-dlp, deno and ffmpeg are installed.")
        return true
    }

    /**
     * makes sure the license files of the installed tools are in `licenses\`. yt-dlp & deno update themselves in place and their releases carry no license file,
     * so they are fetched from their repos. ffmpeg's comes with its zip and is kept by `__installOne()`; the url is only a fallback for installs that
     * predate this folder. A file that is already there is left alone
     */
    __ensureLicenses() {
        DirCreate(this.licenseDir)
        if FileExist(this.binDir "\yt-dlp.exe") {
            if !FileExist(this.licenseDir "\yt-dlp-LICENSE.txt")
                this.__fetch(multiDL.URL_YTDLP_LICENSE, this.licenseDir "\yt-dlp-LICENSE.txt")
            if !FileExist(this.licenseDir "\yt-dlp-THIRD_PARTY_LICENSES.txt")
                this.__fetch(multiDL.URL_YTDLP_THIRD_PARTY, this.licenseDir "\yt-dlp-THIRD_PARTY_LICENSES.txt")
        }
        if FileExist(this.binDir "\deno.exe") && !FileExist(this.licenseDir "\deno-LICENSE.txt")
            this.__fetch(multiDL.URL_DENO_LICENSE, this.licenseDir "\deno-LICENSE.txt")
        if FileExist(this.binDir "\ffmpeg.exe") && !FileExist(this.licenseDir "\ffmpeg-LICENSE.txt")
            this.__fetch(multiDL.URL_FFMPEG_LICENSE, this.licenseDir "\ffmpeg-LICENSE.txt")
    }

    /** the newest ffmpeg release build as `{series, url}` (ie. series `9.0`), or `""` if it couldn't be found out */
    __ffmpegRemote() {
        this.__log("ffmpeg", "> checking GitHub for the newest ffmpeg release", "in")
        try {
            r := cmd.httpGet(multiDL.API_FFMPEG)
            if !r
                throw Error("no reply from GitHub")
            j := JSON.parse(r)
            if !j.Has("assets")
                throw Error(j.Has("message") ? j["message"] : "unexpected reply from GitHub")
            series := "", url := ""
            for a in j["assets"] {
                if RegExMatch(a["name"], "^ffmpeg-n(\d+\.\d+)-latest-win64-gpl-\d+\.\d+\.zip$", &m) && (series = "" || VerCompare(m[1], series) > 0)
                    series := m[1], url := a["browser_download_url"]
            }
            if series = ""
                throw Error("no release build is listed")
            return {series: series, url: url}
        } catch as err {
            this.__log("ffmpeg", "ERROR: couldn't check for a newer ffmpeg: " err.Message)
        }
        return ""
    }

    /**
     * Makes sure the tools are installed, brings them up to date and looks for a newer mult-dl.exe.
     * The updates just happen, the window only shows that they are. A newer mult-dl.exe is announced in the info bar and downloaded from the status bar
     * @param {Boolean} manual `true` when the user asked for the check (also reports when there is nothing to update)
     */
    __runUpdateCheck(manual := false) {
        if this.checking || this.downloading || this.setupBusy || !this.listURL.Enabled
            return
        try {
            this.__checking(true)
            this.__lock(true)
            updated := []
            failed := false
            justInstalled := false

            if this.__toolMissing() {
                this.setupBusy := true
                ok := this.__installTools()
                this.setupBusy := false
                justInstalled := ok
            }

            if !justInstalled && !this.__toolMissing() {
                this.g.Status("upd", "Checking yt-dlp...")
                r := this.sh["ytdlp"].Run("yt-dlp --update-to nightly@latest")
                if r.exitCode != 0
                    failed := true
                else if RegExMatch(r.out, "i)updated yt-dlp|updating to") {
                    updated.Push("yt-dlp")
                    ;// the bundled third-party licenses change with the build, so the copy in `licenses\` is stale now - deleting it makes `__ensureLicenses()` fetch it again below
                    try FileDelete(this.licenseDir "\yt-dlp-THIRD_PARTY_LICENSES.txt")
                }

                this.g.Status("upd", "Checking deno...")
                r := this.sh["app"].Run("deno upgrade")
                if r.exitCode != 0
                    failed := true
                else if RegExMatch(r.out, "i)upgraded successfully")
                    updated.Push("deno")

                this.g.Status("upd", "Checking ffmpeg...")
                this.sh["ffmpeg"].Run("ffmpeg -hide_banner -version")
                Sleep(300) ;// the web request below blocks, let the status show first
                release := this.__ffmpegRemote()
                if !IsObject(release)
                    failed := true
                else {
                    ;// only a new release (ie. 9.0 -> 9.1 -> 10.0) is downloaded, not the daily rebuilds of the same one
                    have := FileExist(this.requiredFilesDir "\ffmpegStamp") ? Trim(FileRead(this.requiredFilesDir "\ffmpegStamp")) : ""
                    if !RegExMatch(have, "^\d+\.\d+$")
                        have := ""
                    newer := (have = "") || VerCompare(release.series, have) > 0
                    this.__log("ffmpeg", "installed release: " (have = "" ? "none" : have) "   newest: " release.series (newer ? "   - updating" : "   - up to date"))
                    if newer {
                        this.__notice("info", "Updating.", "Updating ffmpeg to " release.series " - this can take a moment.", false)
                        this.g.Status("upd", "Updating ffmpeg...")
                        if this.__installOne("ffmpeg")
                            updated.Push("ffmpeg")
                        else
                            failed := true
                    }
                }
                if updated.Length {
                    names := ""
                    for n in updated
                        names .= (names = "" ? "" : ", ") n
                    this.__notice("success", "Updated.", names " updated.")
                } else if manual && failed {
                    this.__notice("warning", "Couldn't check everything.", "Check your connection and try again.")
                }
            }

            this.__ensureLicenses()

            found := this.__checkExeUpdate()
            if found {
                this.__notice("info", "Did you know?", "mult-dl v" this.newVer " is available.", false, true)
            } else if manual && !updated.Length && !failed && !justInstalled {
                this.__notice("success", "You're up to date.", "No updates available.")
            }
        } finally {
            this.setupBusy := false
            this.__checking(false)
            this.__lock(false)
        }
    }

    /** looks for a newer mult-dl.exe. Only does something in the compiled exe. Returns whether one was found */
    __checkExeUpdate() {
        if !A_IsCompiled
            return false
        if !DirExist(A_Temp "\tomshi")
            DirCreate(A_Temp "\tomshi")
        try {
            if FileExist(A_Temp "\tomshi\mult-dl.ahk")
                FileDelete(A_Temp "\tomshi\mult-dl.ahk")
            mainOrDev := this.devOn ? "dev" : "main"
            Download("https://raw.githubusercontent.com/Tomshiii/ahk/refs/heads/" mainOrDev "/Streamdeck%20AHK/download/mult-dl.ahk", A_Temp "\tomshi\mult-dl.ahk")
            readDl := FileRead(A_Temp "\tomshi\mult-dl.ahk")
            dlVer := getLocalVer(readDl,, "currentVer := ", '"')
            if FileExist(A_Temp "\tomshi\mult-dl.ahk")
                FileDelete(A_Temp "\tomshi\mult-dl.ahk")
            if VerCompare(dlVer, currentVer) > 0 {
                this.newVer := dlVer
                this.newBranch := mainOrDev
                return true
            }
        } catch {
            this.__notice("error", "Update check failed.", "An error occurred while checking for a new version of mult-dl.exe. Please try again later.")
        }
        this.newVer := ""
        return false
    }

    /** only the installed copy ever finds a new version, so this always updates in place */
    __downloadExeUpdate() {
        if this.newVer = "" || this.downloading || this.checking
            return
        dest := this.installDir "\update.exe"
        try {
            this.__checking(true)
            this.__lock(true)
            this.__notice("info", "Downloading.", "Downloading mult-dl v" this.newVer "...", false)
            if !this.__fetch("https://github.com/Tomshiii/ahk/raw/refs/heads/" this.newBranch "/Streamdeck%20AHK/download/mult-dl_" this.newVer "-installer.exe", dest) {
                this.__notice("error", "Download failed.", "Could not download the new version. Please try again later.")
                return
            }
            ;// the running exe can't replace itself, so a helper swaps it in once this has exited, then starts the new one
            this.__notice("info", "Restarting.", "Installing v" this.newVer "...", false)
            Run(A_ComSpec ' /c ping 127.0.0.1 -n 3 >nul & move /y "' dest '" "' A_ScriptFullPath '" & start "" "' A_ScriptFullPath '"',, "Hide")
            ExitApp()
        } finally {
            this.__checking(false)
            this.__lock(false)
        }
    }

    /** removes what a stopped download left in the temp folder (only files created since `started`, so older partial downloads can still resume) */
    __cleanupLeftovers(tmpDir, started) {
        loop files tmpDir "\*" {
            if A_LoopFileTimeCreated < started
                continue
            loop 20 {
                try {
                    FileDelete(A_LoopFileFullPath)
                    break
                }
                catch
                    Sleep(100)
            }
        }
        try DirDelete(tmpDir) ;// only succeeds if it is empty
    }

    /** the file name yt-dlp printed (the last line that isn't a warning or an error) */
    __lastFilename(out) {
        found := ""
        for line in StrSplit(out, "`n", "`r") {
            line := Trim(line)
            if line != "" && !RegExMatch(line, "i)^(WARNING|ERROR|\[)")
                found := line
        }
        return found
    }

    /** a title made safe to use in a yt-dlp output template */
    __cleanName(name) {
        name := RegExReplace(name, '[<>:"/\\|?*\x00-\x1F]')
        return Trim(SubStr(StrReplace(name, "%", "%%"), 1, 150), " .")
    }

    /** the yt-dlp arguments for a `"vid"`, `"aud"` or `"thumb"` download */
    __formatArgs(mode, deprio) {
        switch mode {
            case "vid": return ["-f", deprio ? "bv*[vcodec~='^(hev|hvc|h265|hevc)']+ba/bv*[vcodec*=avc1]+ba" : "bestvideo+bestaudio/best", "--merge-output-format", "mp4"]
            case "aud": return ["--extract-audio", "--audio-format", "wav"]
            default:    return ["--write-thumbnail", "--skip-download"]
        }
    }

    /** downloads a section of a video / audio with the progress shown in the bar at the bottom of the window */
    __partDownload(vidOrAud, ck, deprio, custFile, section, duration, yt) {
        folder := RTrim(this.getFile, "\")
        if !DirExist(folder)
            DirCreate(folder)
        ;// a bare `W:` means "the current folder on drive W", the root needs `W:\`
        pFolder := (StrLen(folder) = 2 && SubStr(folder, 2, 1) = ":") ? folder "\" : folder
        outName := yt.defaultFilename
        if (clean := this.__cleanName(custFile)) != ""
            outName := clean ".%(ext)s"
        url := this.partURL.Value

        ;// yt-dlp skips a download whose file already exists, which would swallow a second section of the same video.
        ;// so (like `ytdlp.download()` does) find out what the file will be called and add an index if that name is taken
        this.__jobBar(0, "Preparing...")
        probe := ["--encoding", "utf-8", "--print", "filename", "-o", outName]
        probe.Push(ck*)
        probe.Push("--no-playlist", url)
        resolved := this.__lastFilename(this.sh["ytdlp"].RunOpts(probe).out)
        if resolved != "" {
            SplitPath(resolved,,, &rExt, &rName)
            rExt := (vidOrAud = "aud") ? "wav" : ((rExt = "webm" || rExt = "mkv") ? "mp4" : rExt)
            if FileExist(folder "\" resolved) || FileExist(folder "\" rName "." rExt) {
                idx := 1
                while FileExist(folder "\" rName idx "." rExt)
                    idx++
                outName := StrReplace(rName idx "." rExt, "%", "%%")
            }
        }

        tokens := ["-N", "8", "-o", outName, "--sleep-interval", "3", "--max-sleep-interval", "13", "--download-sections", "*" section
            , "--windows-filenames", "--encoding", "utf-8", "--newline", "--no-quiet", "--progress", "--progress-template", multiDL.PROG
            , "--print", "after_move:FINAL %(filepath)s"]
        tokens.Push(ck*)
        tokens.Push(this.__formatArgs(vidOrAud, deprio)*)
        ;// unfinished files go in our own folder, yt-dlp moves them out once they are complete
        tmpDir := folder "\.mult-dl-temp"
        tokens.Push("-P", pFolder, "-P", "temp:" tmpDir, url)

        errLines := [], finalPaths := [], phase := "dl", shown := -1
        started := A_Now

        update(pct) {
            if pct = shown
                return
            shown := pct
            this.__jobBar(pct, (phase = "conv" ? "Converting " : "Downloading ") pct "%", phase)
            this.__tb(2, pct)
        }
        onLine(line) {
            if phase = "dl" && RegExMatch(line, "PROG\|[^|]*\|[^|]*\|[^|]*\|\s*([\d.]+)%", &m)
                update(Min(99, Floor(Float(m[1]))))
            else if RegExMatch(line, "time=(\d+):(\d+):(\d+(?:\.\d+)?)", &m) && duration > 0
                update(Min(99, Floor((m[1] * 3600 + m[2] * 60 + m[3]) / duration * 100)))
            else if InStr(line, "[VideoConvertor]") || InStr(line, "[ExtractAudio]") {
                phase := "conv", shown := -1
                update(0)
            } else if RegExMatch(line, "^FINAL\s+(.+)$", &m)
                finalPaths.Push(Trim(m[1]))
            else if InStr(line, "ERROR")
                errLines.Push(Trim(line))
        }

        exitCode := this.sh["ytdlp"].RunOpts(tokens, onLine).exitCode
        try DirDelete(tmpDir) ;// only succeeds if it is empty
        if exitCode != 0 && finalPaths.Length = 0 {
            if this.stopped {
                this.__cleanupLeftovers(tmpDir, started)
                this.__jobBar(0, "Stopped", "fail")
                this.__tb(0)
            } else {
                this.__jobBar(100, "Failed", "fail")
                this.__tb(4, 100)
                this.__notice("error", "Download failed.", errLines.Length ? errLines[-1] : "yt-dlp exited with code " exitCode this.__logHint())
            }
            this.__jobHideLater(this.stopped ? 2500 : 6000)
            return false
        }
        ;// reencode to h264 if needed (the same check the Multi tab does)
        if vidOrAud = "vid" {
            for finalPath in finalPaths
                if !this.stopped && FileExist(finalPath)
                    this.__reencode(finalPath, A_Index, finalPaths.Length, yt)
            if this.stopped {
                this.__jobBar(0, "Stopped", "fail")
                this.__tb(0)
                this.__jobHideLater(2500)
                return false
            }
        }
        this.__jobBar(100, "Done")
        this.__tb(2, 100)
        this.__notice("success", "Download complete.", "Saved to " folder)
        if finalPaths.Length
            try explorer.highlightFile(finalPaths[1])
        this.__jobHideLater(3000)
        return true
    }

    /** closes every command line (and so everything they started) */
    __killDownloads(*) {
        for k, s in this.sh
            s.Close()
    }

    /** downloads one list item. `this.curRow` is its row, `__resetRow()` can change it while this runs */
    __multiDownload(url, title, vidOrAud, ck, playlist, yt) {
        folder := RTrim(this.getFile, "\")
        if !DirExist(folder)
            DirCreate(folder)
        pFolder := (StrLen(folder) = 2 && SubStr(folder, 2, 1) = ":") ? folder "\" : folder

        ;// use the list title as the filename, unless it's just the URL fallback or this is a playlist
        outName := yt.defaultFilename
        if !playlist && title != url && !isURL(title) && (clean := this.__cleanName(title)) != ""
            outName := clean ".%(ext)s"

        tokens := ["-N", "8", "-o", outName, "--windows-filenames", "--no-overwrites", "--encoding", "utf-8", "--newline", "--no-quiet", "--progress"
            , "--progress-template", multiDL.PROG, "--print", "after_move:FINAL %(filepath)s"]
        tokens.Push(this.__formatArgs(vidOrAud, this.deprio.Value)*)
        expected := (vidOrAud = "vid") ? 2 : 1   ;// video + audio streams
        tokens.Push(ck*)
        if !playlist
            tokens.Push("--no-playlist")
        ;// unfinished files go in our own folder, yt-dlp moves them out once they are complete
        tmpDir := folder "\.mult-dl-temp"
        tokens.Push("-P", pFolder, "-P", "temp:" tmpDir, url)

        finalPaths := [], item := 1, total := 1, fmt := "", stream := 1, shown := -1, shownSpd := ""
        errLines := []
        this.__status(this.curRow, "preparing...")
        this.__tb(1)
        this.stopped := false
        started := A_Now

        onLine(line) {
            if RegExMatch(line, "PROG\|([^|]*)\|([^|]*)\|([^|]*)\|\s*([\d.]+)%\|(\S*)", &m) {
                idx   := IsInteger(m[1]) ? Integer(m[1]) : 1      ; "NA" when it isn't a playlist
                total := IsInteger(m[2]) ? Integer(m[2]) : 1
                if idx != item {
                    item := idx, stream := 1, fmt := m[3]          ; new playlist item
                } else if m[3] != fmt {
                    if fmt != ""
                        stream++                                   ; second stream (audio) of the same item
                    fmt := m[3]
                }
                within  := Min(1, ((stream - 1) + Float(m[4]) / 100) / expected)
                overall := Min(99, Floor(((item - 1) + within) / total * 100))
                spd := IsNumber(m[5]) ? Format("{:.1f}", Float(m[5]) / 1000000) : ""   ; bytes/s -> MBps
                if overall != shown || spd != shownSpd {
                    shown := overall, shownSpd := spd
                    this.__status(this.curRow, "D" overall "|" spd)
                    this.__tb(2, overall)
                }
            } else if RegExMatch(line, "^FINAL\s+(.+)$", &m)
                finalPaths.Push(Trim(m[1]))
            else if InStr(line, "ERROR")
                errLines.Push(Trim(line))
        }

        exitCode := this.sh["ytdlp"].RunOpts(tokens, onLine).exitCode
        try DirDelete(tmpDir) ;// only succeeds if it is empty
        partial := (exitCode != 0 && finalPaths.Length > 0)
        if exitCode != 0 && !partial {
            this.__tb(this.stopped ? 0 : 4, 100)
            if this.stopped
                this.__cleanupLeftovers(tmpDir, started)
            this.__status(this.curRow, this.stopped ? "stopped" : "failed")
            if !this.stopped
                this.g.Notify("Download failed", errLines.Length ? errLines[-1] : "yt-dlp exited with code " exitCode this.__logHint(), "error")
            return false
        }

        ;// reencode to h264 if needed
        if vidOrAud = "vid" {
            for finalPath in finalPaths
                if !this.stopped && FileExist(finalPath)
                    this.__reencode(finalPath, A_Index, finalPaths.Length, yt)
        }
        if this.stopped {
            this.__status(this.curRow, "stopped")
            this.__tb(0) ;// late output read after the stop can turn the bar green again
            return false
        }
        this.__tb(2, 100)
        this.__status(this.curRow, "100")
        return true
    }

    /**
     * reencodes a file to h264 in place, unless its video is already h264 / hevc.
     * Progress shows on the bottom bar for a `Part` download, otherwise on the current list row
     */
    __reencode(path, idx, count, yt) {
        if this.partActive
            this.__jobBar(100, "Checking codec...", "conv")
        else
            this.__status(this.curRow, "Checking codec...")
        info := cmd.result(Format('ffprobe -v error -select_streams v:0 -show_entries stream=codec_name:format=duration -of default=noprint_wrappers=1 "{1}"', path))
        codec := RegExMatch(info, "codec_name=(\w+)", &c) ? c[1] : ""
        if codec = "" || codec = "h264" || codec = "hevc"
            return
        duration := RegExMatch(info, "duration=([\d.]+)", &d) ? Float(d[1]) : 0

        SplitPath(path, &name, &dir)
        temp := dir "\temp_" name
        label := "reencode" (count > 1 ? " " idx "/" count : "")
        shown := -1
        show(pct) {
            if pct = shown
                return
            shown := pct
            if this.partActive
                this.__jobBar(pct, label " " pct "%", "conv")
            else
                this.__status(this.curRow, "E" pct "|" label)
            this.__tb(2, pct) ;// green: a changing state while the value updates makes the taskbar flicker
        }
        onLine(line) {
            if duration > 0 && RegExMatch(line, "^out_time_us=(\d+)", &m)
                show(Min(99, Floor(Integer(m[1]) / (duration * 1000000) * 100)))
        }
        show(0)

        static gpu := useNVENC() ;// the probe queries WMI and spawns ffmpeg, and the answer can't change while this script is running
        enc := (gpu = true) ? yt.defaultGPU : yt.defaultCPU
        ffCmd := Format('ffmpeg -y -nostdin -loglevel error -nostats -progress pipe:1 -i "{1}" {2} -c:a aac -b:a 192k "{3}"', path, enc, temp)
        if this.sh["ffmpeg"].Run(ffCmd, onLine).exitCode = 0 && FileExist(temp) {
            FileMove(temp, path, 1)
            return
        }
        loop 20 {
            try {
                if FileExist(temp)
                    FileDelete(temp)
                break
            }
            catch
                Sleep(100)
        }
        if !this.stopped
            this.g.Notify("Re-encode failed", name " was kept in its original codec" this.__logHint(), "error")
    }

    /** taskbar progress. state: 0 none, 1 marquee, 2 green, 4 red, 8 yellow. pct "" keeps the current value. Only talks to the taskbar when something changed, as repeating the same state makes the bar flicker */
    __tb(state, pct := 0) {
        static tbl := 0, tried := false, lastState := -1, lastPct := -1
        if !tried {
            tried := true
            try {
                tbl := ComObject("{56FDF344-FD6D-11d0-958A-006097C9A090}", "{EA1AFB91-9E28-4B86-90E9-9E9F8A5EEFAF}")
                ComCall(3, tbl)   ; HrInit
            } catch
                tbl := 0
        }
        if !tbl
            return
        hwnd := this.g.Gui.Hwnd
        changed := (state != lastState)
        if changed
            lastPct := -1
        valueSet := false
        if state && pct != "" && pct != lastPct {
            ComCall(9, tbl, "Ptr", hwnd, "UInt64", pct, "UInt64", 100)      ; SetProgressValue
            lastPct := pct, valueSet := true
        }
        ;// setting a value can drop yellow/red back to normal for a moment, so those are re-applied after every value (state last)
        if changed || (valueSet && (state = 4 || state = 8)) {
            ComCall(10, tbl, "Ptr", hwnd, "UInt", state)                    ; SetProgressState
            lastState := state
        }
    }

    /** pauses / resumes / stops whatever the command lines are running. action: "pause", "resume" or "stop" */
    __ctl(action) {
        acted := 0
        for k, s in this.sh
            acted += s.Ctl(action).Length
        ;// ie. waiting between two downloads
        if !acted
            this.__log("app", "> " action ": nothing is running right now", "in")
    }
}

multiDL()