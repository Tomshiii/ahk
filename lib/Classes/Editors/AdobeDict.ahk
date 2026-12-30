/************************************************************************
 * @description Shared base class for `premDict` and `aeDict`. Holds all of the logic required to read Adobe's localisation dictionaries (locale resolution, dictionary parsing, unescaping, accelerator stripping) so it only needs to be written/maintained once.
 *
 * Everything that differs between the two apps (dictionary folder, window title, installed language lookup, how to ask UXP for the active language) is exposed as a static property/hook that the derived class overrides.
 *
 * Because AHK static methods are inherited and `this` is always the *derived* class when calling `premDict.loc()`/`aeDict.loc()`, any state assigned here (`this.__locale := ...`, etc) is stored per app automatically.
 *
 * Derived classes are expected to declare their own `__app` & override the hooks below.
 * @author tomshi
 * @date 2026/12/30
 * @version 1.0.3
 ***********************************************************************/
; { \\ #Includes
#Include '%A_Appdata%\tomshi\lib'
#Include Classes\ptf.ahk
#Include Classes\CLSID_Objs.ahk
#Include Classes\errorLog.ahk
; }

class AdobeDict {

    ;// ====== identity / per app configuration (override in the derived class) ======
    static __app := ""      ;// `prem` / `ae` - also the `CLSID_Objs` object name

    ;// ====== hooks (override in the derived class) ======
    /** @returns {String} the folder containing the locale folders, with a trailing `\` */
    static __getDictDir() => ""

    /** @returns {String} the app's window title */
    static __getWinTitle() => ""

    /** @returns {String} the installed language(s) as per the app's `application.xml` */
    static __getInstalledLocale() => ""

    /**
     * lets a derived class point a given locale at a specific dictionary file instead of searching the app's locale folder. Used when `loc()` isn't given a `file`, or is given a `file` with the same name as the one returned.
     * @param {String} locale the resolved locale, eg. `en_US`
     * @returns {String} full path to the file to use, or `""` to use the default behaviour
     */
    static __getLocaleFile(locale) => ""

    /** @returns {String | Any} ask the UXP plugin for the active UI language, eg. `en-US` */
    static __getActiveLocale() => ""

    /** @returns {String} the host app's resolved locale, eg. `en_US` */
    static locale() => this.__resolveLocale(this.__getDictDir())

    ;// ====== state (assigned per derived class on first write) ======
    static __locale      := ""
    static __localeFinal := false   ; true once UXP has confirmed the active UI language
    static __uxpTry      := 0
    static uxpRetryMS    := 5000    ; don't re-ask UXP more often than this while it isn't answering

    /**
     * The dictionary cache. Created lazily so each derived class gets its own `Map` rather than all of them mutating the one declared on the base
     * @returns {Map}
     */
    static __cache() {
        if !this.HasOwnProp("__dictCache")
            this.__dictCache := Map()
        return this.__dictCache
    }

    /**
     * Returns the localised string for a dictionary key in the installed locale of the app.
     * @param {String} key     e.g. "$$$/UXP/Transcription/ViewOptions/Cancel" (leading "$$$/" is optional)
     * @param {String} file    optional dictionary file name, "{locale}" is replaced with the locale,
     *                         e.g. "zdictionary_PPRO_{locale}.dat". Full paths also work.
     *                         If omitted, every *.dat / *.dict in the locale folder is searched.
     * @param {String} default returned if the key isn't found
     * @param {Boolean} stripAccel remove menu accelerator markers, see `__stripAccel()`
     * @returns {String}
     */
    static loc(key, file := "", default := "", stripAccel := false) {
        dir    := this.__getDictDir()
        locale := this.__resolveLocale(dir)
        dir .= locale

        files := []
        override := this.__getLocaleFile(locale)
        if override != ""
            SplitPath(override, &overrideName)
        if file != ""
            file := StrReplace(file, "{locale}", locale)
        ;// the override is used when no file was asked for, or when the file asked for is the one being overridden
        if override != "" && (file = "" || file = overrideName)
            files.Push(override)
        else if file != "" {
            files.Push(InStr(file, ":") ? file : dir "\" file)
        } else {
            loop files dir "\*.*"
                if A_LoopFileExt = "dat" || A_LoopFileExt = "dict"
                    files.Push(A_LoopFileFullPath)
        }

        core := LTrim(RegExReplace(key, "^\$\$\$"), "/")
        candidates := [key]
        for pre in ["$$$/", "$$$", "$$$//"] {
            k := pre core
            if k != key
                candidates.Push(k)
        }

        for f in files {
            text := this.__dictText(f)
            if text = ""
                continue
            for k in candidates {
                needle := "`r`n`"" k "="
                if !(p := InStr(text, needle, true))
                    continue
                vStart := p + StrLen(needle)
                vEnd := InStr(text, "`"`r`n", true, vStart)
                val := this.__unescape(SubStr(text, vStart, vEnd - vStart))
                val := RegExReplace(val, " @\d+") ; "Encoding @0" -> "Encoding"
                return stripAccel ? this.__stripAccel(val) : val
            }
        }
        errorLog(TargetError("Failed to determine local string. Using default: " default, -2), key)
        return default
    }

    /**
     * Resolves which dictionary folder to use. Active UI language (UXP) wins and is then final.
     * Until UXP answers, the best guess from application.xml is cached and reused.
     */
    static __resolveLocale(dir) {
        if this.__localeFinal {
            coreLocale := CLSID_Objs.loadProp(this.__app, this.__app "Dict_Locale")
            if coreLocale != "" {
                this.__locale := coreLocale
                return this.__locale
            }
        }

        ;// ask UXP, but not on every call while it's unavailable
        if WinExist(this.__getWinTitle()) && (A_TickCount - this.__uxpTry) >= this.uxpRetryMS {
            this.__uxpTry := A_TickCount
            try {
                resp := this.__getActiveLocale()
                if resp is String {
                    active := StrReplace(resp, "-", "_")
                    if active != "" && DirExist(dir active) {
                        this.__localeFinal := true
                        return this.__locale := active
                    }
                }
            }
        }

        ;// UXP isn't available yet: keep using whatever we already settled on
        if this.__locale != ""
            return this.__locale

        ;// first run: guess from application.xml. First installed language with a dictionary folder wins,
        ;// otherwise the first language listed, and only if the xml gave nothing at all do we use en_US
        first := ""
        for lang in StrSplit(this.__getInstalledLocale(), [",", ";", "|", " ", "`t", "`n"], " `t`r`n") {
            lang := StrReplace(Trim(lang), "-", "_")
            if lang = ""
                continue
            if first = ""
                first := lang
            if DirExist(dir lang)
                return this.__locale := lang
        }
        if first != ""
            return this.__locale := first
        return "en_US" ;// nothing retrieved so return default. not cached, so the xml/uxp gets retried next call
    }

    static __dictText(path) {
        if this.__cache().Has(path)
            return this.__cache()[path]
        try text := FileRead(path, "UTF-8")             ; "UTF-8" strips the BOM, CRLFs stay raw
        catch
            text := ""
        if text != ""                                   ; normalise so the first/last lines match too
            text := "`r`n" RTrim(text, "`r`n") "`r`n"
        return this.__cache()[path] := text
    }

    static __unescape(s) {
        ; drop translator comment, expand #{endl}
        if p := InStr(s, "#{comment}", true)
            s := SubStr(s, 1, p - 1)
        s := StrReplace(s, "#{endl}", "`n")
        if !InStr(s, "\")
            return s

        out := "", i := 1, len := StrLen(s)
        while i <= len {
            j := InStr(s, "\", true, i)
            if !j {
                out .= SubStr(s, i)
                break
            }
            out .= SubStr(s, i, j - i)
            if j = len {                                ; lone trailing backslash
                out .= "\"
                break
            }
            ; run of \xHH bytes -> UTF-8 decode (e.g. \xc3\x97 -> ×)
            if RegExMatch(s, "\G(?:\\x[0-9A-Fa-f]{2})+", &m, j) {
                hex := StrReplace(m[0], "\x")
                buf := Buffer(StrLen(hex) // 2)
                loop buf.Size
                    NumPut("UChar", Integer("0x" SubStr(hex, A_Index * 2 - 1, 2)), buf, A_Index - 1)
                out .= StrGet(buf, "UTF-8")
                i := j + m.Len
                continue
            }
            c := SubStr(s, j + 1, 1)
            switch c {
                case "n": out .= "`n"
                case "r": out .= "`r"
                case "t": out .= "`t"
                case "0": out .= ""                     ; padding nulls
                default:  out .= c                      ; \\  \"  \'  \?  \<space>  \{ ...
            }
            i := j + 2
        }
        return out
    }

    /**
     * Removes menu accelerator markers: "&Project" -> "Project", "&&" -> "&", "設定(&P)" -> "設定"
     */
    static __stripAccel(s) {
        s := RegExReplace(s, "\(&.\)")      ; CJK style: text(&P)
        return RegExReplace(s, "&(&?)", "$1") ; "&&" -> "&", "&P" -> "P"
    }
}