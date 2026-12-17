/************************************************************************
 * @description Shared base class for reading the localisation files of third party plugins (eg. `Universe`) from within `premDict` / `aeDict` based scripts. Extends `AdobeDict` so the cache, unescaping and accelerator stripping are reused, but replaces `loc()` with a version that reads plugin translation files instead of the host app's dictionaries.
 *
 * The plugin follows whatever language the host app is using. The host's resolved locale (`premDict.locale()` / `aeDict.locale()`) is converted to the plugin's spelling (`en_US` -> `en-US`) and used to build the file name. If the plugin has no file for that language, `__fallbackLocale` is tried next.
 *
 * Everything that differs between plugins (translation folder, file name pattern, host app, file format) is exposed as a static property/hook that the derived class overrides. The default `__parse()` / `__lookup()` handle `.json` files with dotted keys (eg. `ccui.browserGrid.custom`); override them for any other format.
 *
 * Because AHK static methods are inherited and `this` is always the *derived* class when calling `universeDict.loc()` etc, the dictionary cache is stored per plugin automatically (see `AdobeDict.__cache()`).
 *
 * Derived classes are expected to override `__host` & `__getPluginDir()` at minimum.
 * @author tomshi
 * @date 2026/12/17
 * @version 1.0.0
 ***********************************************************************/
; { \\ #Includes
#Include '%A_Appdata%\tomshi\lib'
#Include Classes\ptf.ahk
#Include Classes\null.ahk
#Include Classes\Editors\AdobeDict.ahk
#Include Other\JSON.ahk
; }

class PluginDict extends AdobeDict {

    ;// ====== per plugin configuration (override in the derived class) ======
    static __host           := ""                   ;// the host dict class: `premDict` / `aeDict`
    static __filePattern    := "ccui_{locale}.json" ;// "{locale}" is replaced with the plugin style locale
    static __fallbackLocale := "en-US"              ;// used when the plugin has no file for the host's language

    /** @returns {String} folder holding the plugin's translation files, no trailing `\` */
    static __getPluginDir() => ""

    /** @returns {Any} the host class to take the locale from. Override if one plugin serves both apps */
    static __getHost() => this.__host

    /** converts the host locale (`en_US`) to how the plugin spells it (`en-US`) */
    static __toPluginLocale(locale) => StrReplace(locale, "_", "-")

    /** reads a file into whatever structure `__lookup` understands, or `null` on failure. Override for other formats */
    static __parse(path) {
        try return JSON.parse(FileRead(path, "UTF-8"))
        return null
    }

    /** @returns {String | null} the value for `key` in a parsed file, or `null` if not found. Override for other formats */
    static __lookup(data, key) {
        node := data
        for part in StrSplit(key, ".") {
            if node is Map && node.Has(part)
                node := node[part]
            else
                return null
        }
        return node is String ? node : null
    }

    /**
     * @param {String} key        dotted path, e.g. "ccui.browserGrid.custom"
     * @param {String} file       optional file name ("{locale}" allowed) or full path. Default: `__filePattern`
     * @param {String} default    returned if the key isn't found
     * @param {Boolean} stripAccel kept for signature compatibility
     * @param {Map|Object} vars   optional, replaces `{{VAR_x}}`, e.g. {NAME: "foo", COUNT: 3}
     */
    static loc(key, file := "", default := "", stripAccel := false, vars := "") {
        host   := this.__getHost()
        locale := this.__toPluginLocale(host.locale())
        dir    := this.__getPluginDir()

        for loc in [locale, this.__fallbackLocale] {
            name := StrReplace(file != "" ? file : this.__filePattern, "{locale}", loc)
            path := InStr(name, ":") ? name : dir "\" name
            if !FileExist(path)
                continue
            cache := this.__cache()
            if !cache.Has(path)
                cache[path] := this.__parse(path)
            data := cache[path]
            if data == null
                continue
            val := this.__lookup(data, key)
            if val != null {
                if vars != ""
                    for k, v in (vars is Map ? vars : vars.OwnProps())
                        val := StrReplace(val, "{{VAR_" k "}}", v)
                return stripAccel ? this.__stripAccel(val) : val
            }
        }
        errorLog(TargetError("Failed to determine local string. Using default: " default, -2), key)
        return default
    }
}