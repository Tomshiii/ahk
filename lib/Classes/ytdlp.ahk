/************************************************************************
 * @description a class to contain any ytdlp wrapper functions to allow for cleaner, more expandable code
 * @author tomshi
 * @date 2026/12/30
 * @version 1.2.11
 ***********************************************************************/

; { \\ #Includes
#Include "%A_Appdata%\tomshi\lib"
#Include Classes\tool.ahk
#Include Classes\cmd.ahk
#Include Classes\ffmpeg.ahk
#Include Classes\clip.ahk
#Include Classes\obj.ahk
#Include Classes\errorLog.ahk
#Include Classes\switchTo.ahk
#Include Classes\explorer.ahk
#Include Classes\notifyExt.ahk
#Include Classes\null.ahk
#Include Other\JSON.ahk
#Include Other\Notify\Notify.ahk
#Include Functions\getHTMLTitle.ahk
; }


class ytdlp {

    doAlert := true

    links := [
        "https://www.youtube.com/",  "https://youtu.be/",
        "https://www.twitch.tv/",    "https://clips.twitch.tv/",
        "https://www.tiktok.com/",
        "https://www.facebook.com/", "https://www.instagram.com/",
        "https://old.reddit.com/",   "https://www.reddit.com/",
        "https://x.com/"
    ]
    URL := ""
    defaultCommand      := 'yt-dlp {1} -P `"{2}`" `"{3}`"'
    defaultVideoCommand := '-N 8 -o "{1}" -f "bestvideo+bestaudio/best" --verbose --windows-filenames --no-overwrites --merge-output-format mp4 {2}'
    defaultPostProcess  := 'ffmpeg -i "{2}\{3}" {1} -c:a aac -b:a 192k "{2}\temp_{3}" && del /f /q "{2}\{3}" && move /y "{2}\temp_{3}" "{2}\{3}"'
    defaultCPU          := "-c:v libx264 -crf 21 -preset medium"
    defaultGPU          := "-c:v h264_nvenc -preset 8 -cq 19"
    defaultAudioCommand := '-N 8 -o "{1}" --verbose --windows-filenames --no-overwrites --extract-audio --audio-format wav {2} --print after_move:filepath'
    defaultFilename := "%(title).50s [%(id)s].%(ext)s"
    playlistFilename := "%(title).50s.%(ext)s"
    command := ""
    check := false
    checkClipState := false
    currentName := ""

    /** generates a tooltip to alert the user the process has completed */
    __finished() => (this.doAlert = true) ? notifyExt.showIfNotExist("ytdlpComplete",, 'yt-dlp process has completed!', 'C:\Windows\System32\imageres.dll|icon56', 'Speech Disambiguation',, 'dur=4 bdr=Lime show=Fade@250 hide=Fade@250 maxW=400') : ""

    /**
     * Checks the desired filepath to see if a file of the desired name already exists
     * @param {String} filename the name of the file you wish to check for (**not** including filetype)
     * @param {String} dir the directory you wish to search within (**without** a trailing backslash)
     * @returns {Integer} the filename index
     */
    __getIndex(filename, dir) {
        if !FileExist(dir "\" filename)
            return ""
        newFilename := obj.SplitPath(filename)
        index := 1
        loop files dir "\*", "F" {
            loopObj := obj.SplitPath(A_LoopFilePath)
            if loopObj.NameNoExt != newFilename.NameNoExt index
                continue
            index++
            newFilename.NameNoExt := newFilename.NameNoExt index
        }
        return index
    }


    /**
     * Handles converting a file to h264. This is useful when using video editing programs such as Premiere Pro as it doesn't support the filetypes that youtube stores newer videos in (.webm & vp9/av1)
     * @param {String} filepath the filepath (including filename but extension type is not required)
     * @param {String} title the desired output filename. can be omitted but may encounter issues if the resulting file is the same name as the input file
     */
    reencode(filepath, title?) {
        if this.URL = "" && !IsSet(title)
            return false
        splitFilePath := obj.SplitPath(filepath)
        ytTitle := (this.URL != "" && !IsSet(title)) ? getHTMLTitle(this.URL) : title
        if !FileExist(splitFilePath.dir "\" splitFilePath.NameNoExt ".*")
            return false
        ext := ""
        loop files splitFilePath.dir "\*.*", "F" {
            if A_LoopFileName != splitFilePath.NameNoExt "." A_LoopFileExt
                continue
            ext := "." A_LoopFileExt
        }
        ffmpeg().reencode_h26x(splitFilePath.dir "\" splitFilePath.NameNoExt ext, ytTitle)
        ;// only delete the source once the h26x output exists, otherwise a failed ffmpeg would destroy the original
        if !FileExist(splitFilePath.dir "\" ytTitle ".mp4") {
            errorLog(TargetError("Reencode failed - output file not found", -1),, true)
            return false
        }
        FileDelete(splitFilePath.dir "\" splitFilePath.NameNoExt ext)
    }

    /**
     * Pass a youtube url, get just the ID back
     * @param {String} [url]
     * @returns {String | null}
     */
    __getYouTubeID(url) {
        if RegExMatch(url, "(?:youtu\.be/|[?&]v=|/embed/|/shorts/|/live/)([\w-]{11})", &m)
            return m[1]
        return null
    }

    /**
     * Formats a youtube title.
     * @param {String} [title]
     * @param {String} [id]
     * @param {Integer} [charLimit=50]
     * @returns {String}
     */
    __formatTitle(title, id, charLimit := 50) {
        ; strip characters Windows forbids in filenames
        title := RegExReplace(title, '[<>:"/\\|?*]', "")
        short := SubStr(title, 1, charLimit)
        return filename := short " [" id "]"
    }

    /**
     * @param {String} [url]
     * @param {Boolean} [formatOutput=false]
     * @returns {String | null}
     */
    __getTitle(url, formatOutput := false) {
        try {
            cmnd := "https://www.youtube.com/oembed?url=" url "&format=json"
            r := cmd.httpGet(cmnd)
            t := JSON.parse(r)
            if !formatOutput
                return t["title"]
            return this.__formatTitle(t["title"], this.__getYouTubeID(url))
        }
        return null
    }

    /**
     * ## This function requires [yt-dlp](https://github.com/yt-dlp/yt-dlp) to be installed correctly on the users system
     * ### If this function is called more than once and before the previous instance is able to begin downloading, both instances may error out.
     *
     * @param {String} [args] is any arguments you wish to pass to yt-dlp
     * @param {String} [folder] is the folder you wish the files to save. If not provided, it will default to `\Downloads\tomshi`
     * @param {String} [URL] pass through a URL instead of using the user's clipboard
     * @param {String} [filename=this.defaultFileName] sets the filename of the downloaded file. Defaults to `this.defaultFilename`
     * @param {Boolean} [openDirOnFinish=true] determines whether the destination directory will be opened once the download process is complete. Defaults to `true`
     * @param {String/boolean} [postArgs=this.defaultPostProcess] any cmdline args you wish to execute after the initial download. By default this process will determine the codec of the downloaded file and if it isn't `h264` or `h265` it will reencode the file to `h264`. *Please note:* If you pass custom arguments to this parameter the prementioned codec check will **no longer** occur. You may also pass `false` to prevent any post download execution.
     * @param {String} [cookies="--cookies-from-browser firefox"] determines whether to pass cookies to various yt-dlp commands. Generally either the default or `""` is recommended. Pulling cookies from chrome can be a lot more challenging
     * @param {Boolean} [playlist=false] determine whether you wish for ytdlp to download the entire playlist (by default any playlist link will automatically download the entire playlist, even if you're within an individual video).
     */
    download(args, folder := "", URL := "", filename := this.defaultFilename, openDirOnFinish := true, postArgs := this.defaultPostProcess, cookies := "--cookies-from-browser firefox", playlist := false) {
        if (Type(args) != "string" || Type(folder) != "string") {
                ;// throw
                errorLog(TypeError("Invalid value type passed to function", -1),,, 1)
            }
        if folder = "" {
            dlFolder := RegRead("HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Explorer\Shell Folders", "{374DE290-123F-4565-9164-39C4925E467B}", EnvGet("USERPROFILE") "\Downloads")
            if !DirExist(dlFolder "\tomshi")
                DirCreate(dlFolder "\tomshi")
            folder := dlFolder "\tomshi"
        }
        filename := filename = "" ? this.defaultFilename : filename
        check := false
        origFold := folder
        if (StrLen(folder) = 2 && SubStr(folder, 2, 1) = ":") || (StrLen(folder) = 3 && SubStr(folder, 2, 2) =":\")
            folder := SubStr(folder, 1, 1) ":\\"
        if !DirExist(folder) ;saftey check
            folder := A_ScriptDir

        ;// verify links
        for v in this.links {
            if InStr(URL, v) {
                this.check := true
                this.URL := URL
                break
            }
        }
        if !this.check {
            if response := MsgBox("The clipboard may not contain a URL verified to work with yt-dlp.`n`nDo you wish to attempt the download anyway?", "Attempt Download?", "4 16 256 4096") = "No" {
                return URL
            }
            this.URL := URL
        }

        isAud := (args = this.defaultAudioCommand) ? true : false
        switch playlist {
            case false:
                mNotifyGUI_Prog := Notify.Show(, 'Determining name of the output file...', 'C:\Windows\System32\imageres.dll|icon86', 'Windows Balloon',, 'dur=6 maxW=400 bdr=0x75AEDC')
                outputFileName := (filename = this.defaultFilename) ? this.defaultFilename : RegExReplace(filename, '[<>:"/\\|?*\x00-\x1F]') . ".%(ext)s"
                if args = this.defaultAudioCommand || args = this.defaultVideoCommand
                    args := Format(args, "{}", cookies " --no-playlist")
                nameOutput := cmd.result(Format('yt-dlp --print filename -o "{1}" "{2}" {3}', outputFileName, this.URL, cookies " --no-playlist"))
                SplitPath(nameOutput,,, &ext, &nameNoExt)
                ext := (isAud = false) ? ((ext = "webm" || ext = "mkv") ? "mp4" : ext) : "wav"
                checkPath1 := WinGet.pathU(folder "\" nameOutput)
                checkPath2 := WinGet.pathU(folder "\" nameNoExt "." ext)
                needsCookies := (cookies != false && !InStr(args, cookies)) ? A_Space cookies : ""
                if FileExist(checkPath1) || FileExist(checkPath2) {
                    index := 1
                    loop {
                        if FileExist(folder "\" nameNoExt String(index) "." ext) {
                            index++
                            continue
                        }
                        nameNoExt := nameNoExt String(index)
                        args := Format(args needsCookies, nameNoExt "." ext)
                        break
                    }
                }
                else {
                    args := Format(args needsCookies, nameNoExt "." ext)
                }
                Notify.Destroy(mNotifyGUI_Prog['hwnd'])
            case true:
                listNames := []
                mNotifyGUI_Prog := Notify.Show(, 'Determining names of the output files...`nThis may take a while for large playlists...', 'C:\Windows\System32\imageres.dll|icon86', 'Windows Balloon',, 'dur=20 maxW=400 bdr=0x75AEDC')
                playlistData := cmd.result(Format('yt-dlp --flat-playlist --restrict-filenames --print "%(id)s | %(title)S | %(url)s" "{1}" {2}', this.URL, cookies))
                if args = this.defaultAudioCommand || args = this.defaultVideoCommand
                    args := Format(args, "{}", cookies)
                playlistDataArr := []
                for v in playlistStrSplit := StrSplit(playlistData, ["`n", "`r", " | "]) {
                    if Mod(A_Index, 3) != 0
                        continue
                    playlistDataArr.Push({url: playlistStrSplit[A_Index], title: SubStr(playlistStrSplit[A_index-1], 1, 46-(StrLen(playlistStrSplit[A_Index-2])+3)) " [" playlistStrSplit[A_Index-2] "]"})
                }
                Notify.Destroy(mNotifyGUI_Prog['hwnd'])

                needsCookies := (cookies != false && !InStr(args, cookies)) ? A_Space cookies : ""
                origArgs := args needsCookies
                for vObj in playlistDataArr {
                    loopArgs := origArgs
                    curDlNotify := Notify.Show(, "Downloading: " vObj.title, 'C:\Windows\System32\imageres.dll|icon86',,, 'dur=0 maxW=400 bdr=0x75AEDC')
                    ;ext := (isAud = false) ? ((ext = "webm" || ext = "mkv") ? "mp4" : ext) : "wav"
                    ;// lets just assume and hope for the best, what could go wrong
                    ext := (isAud = false) ? "" : "wav"
                    loopArgs := (isAud = false) ? Format(loopArgs, vObj.title) : Format(loopArgs, vObj.title "." ext)
                    this.currentName := vObj.title "." ext
                    folderU := WinGet.pathU(origFold)
                    folderU := (SubStr(folderU, -1, 1) = "\") ? SubStr(folderU, 1, StrLen(folderU)-1) : folderU
                    currCommand := Format(this.defaultCommand, loopArgs, folder, vObj.url)
                    ;// running command
                    (isAud = true) ? path := cmd.result(currCommand) : cmd.run(,,, currCommand,, "Hide")
                    Notify.Destroy(curDlNotify['hwnd'])
                }

                return
        }

        this.currentName := nameNoExt "." ext
        folderU := WinGet.pathU(origFold)
        folderU := (SubStr(folderU, -1, 1) = "\") ? SubStr(folderU, 1, StrLen(folderU)-1) : folderU
        this.command := Format(this.defaultCommand, args, folder, this.URL)

        ;// running command
        (isAud = true) ? path := cmd.result(this.command) : cmd.run(,,, this.command)
        if IsSet(path) && path != "" {
            SplitPath(path, &outname)
            this.currentName := outname
        }
        ;// determine if the downloaded file is a video file
        fmpg := ffmpeg()
        fmpg.doAlert := false ;// stops the traytip
        isVideo := fmpg.isVideo(folderU "\" this.currentName)
        switch {
            ;// determining what post args to perform
            case (isVideo = true && postArgs != false && postArgs == this.defaultPostProcess):
                ;// determining whether to use cpu encoding or gpu encoding
                fixArgs := (useNVENC() = true) ? Format(postArgs, this.defaultGPU, folderU, this.currentName) : Format(postArgs, this.defaultCPU, folderU, this.currentName)
                ;// determining if downloaded file needs to be reencoded
                getEncoding := cmd.result(Format('ffprobe -v error -select_streams v:0 -show_entries stream=codec_name -of default=noprint_wrappers=1:nokey=1 "{1}"', folderU "\" this.currentName))
                if getEncoding != "h264" && getEncoding != "h265" {
                    Notify.Show(, 'Downloaded file is being reencoded to h264 for NLE compatibility', 'C:\Windows\System32\imageres.dll|icon86', 'Windows Balloon',, 'dur=6 maxW=400 bdr=0x75AEDC')
                    cmd.run(,,, fixArgs)
                }
            case (isVideo = true && postArgs != false && postArgs !== this.defaultPostProcess): cmd.run(,,, postArgs)
        }
        if openDirOnFinish = true
            explorer.highlightFile(folder "\" this.currentName)
        return
    }

    __Delete() {
        this.__finished()
    }
}