---
name: ahk-v2
description: 'Use when writing, editing, reviewing, or debugging AutoHotkey v2 code in the Tomshiii/ahk repo (E:\Github\ahk) — creating a new .ahk entry point or lib file, adding hotkeys/hotstrings, touching Core Functionality.ahk, returning or checking the repo''s `null` tri-state, or using the repo lib (ptf, CLSID_Objs, errorLog, notifyExt, Settings/UserPref, prem/AE/Ps/Resolve, editors/browser). Encodes this repo''s v2.0-only target, include-resolution trick, boilerplate, cross-script COM pattern, null/false/error-handling contract, and style rules.'
---

# Local Documentation
Local documentation can be found at `C:\Program Files\AutoHotkey\v[current ahk version]\AutoHotkey.chm`. Reference it whenever possible.

# Online Documentation
Online documentation can be found at `https://www.autohotkey.com/docs/v2/`. Reference it as a fallback.
Forums can be found at `https://www.autohotkey.com/boards/` ensure you only check v2 threads. Avoid v1 and v2.1 threads.

# AutoHotkey v2 — Tomshiii/ahk repo

This repo is **AutoHotkey v2.0 only**. `README.md` states it will not function below v2.0 and is expected to have issues on v2.1 alpha. The machine target is v2.0 (`C:\Program Files\AutoHotkey\v2\AutoHotkey64.exe`, currently 2.0.35). Do not introduce v2.1-only syntax into first-party files; the only v2.1 artefact in the tree is a commented-out `#Requires` inside vendored `lib\Other\ThioJoe\`.

No v1 syntax, ever. There are zero v1 leftovers in first-party code — keep it that way.

## First: know where the code actually runs from

`lib\` is **moved out of the repo at install time** into `%A_Appdata%\tomshi\lib` (`Support Files\Release Assets\installGUI.ahk`: `DirMove(this.InstallDir "\lib", A_AppData "\tomshi\lib", 2)`).

- For a user there is no `<repo>\lib`; however in a dev install it will be there (it is symlinked into `%A_AppData%\tomshi\lib`)
- The install location is recorded in the file `%A_Appdata%\tomshi\installDir` (read by `ptf.rootDir` and by `Core Functionality.ahk`, which throws `TargetError` if the script has been moved since install). `%A_Appdata%\tomshi\version` holds the version.
- **Never hardcode `E:\Github\ahk\...` or a drive letter.** Use `ptf.*` paths.

## Decide the file type before you write anything

**Entry point** (a script AHK launches): gets `#SingleInstance`, optional `#Requires`, includes, top-level statements.
**Lib file** (`lib\**\*.ahk`): gets the header block and its own includes — **no `#Requires`, no `#SingleInstance`, no `Persistent()`**. Lib files rely on being included by a pinned entry point. Adding `#SingleInstance Force` to a lib file is a bug.

### Minimal real entry point (`Streamdeck AHK\speed\speed200.ahk`, whole file)

```autohotkey
; { \\ #Includes
#Include '%A_Appdata%\tomshi\lib'
#Include Classes\ptf.ahk
#Include Functions\SD Functions\speed.ahk
; }

if WinActive(editors.Premiere.winTitle)
    speed("200")
```

### Canonical heavier entry point (`Core Functionality.ahk`)

```autohotkey
/************************************************************************
 * @description what this file does
 * @author tomshi
 * @date 2026-12-27
 * @version 1.0.0
 ***********************************************************************/

#SingleInstance Force
#Requires AutoHotkey v2.0

SetWorkingDir(ptf.rootDir)
Persistent()                        ; only if the script must outlive its top-level code
TraySetIcon(ptf.SupportFiles "\Icons\myscript.ico")

; { \\ #Includes
#Include '%A_Appdata%\tomshi\lib'
#Include *i Classes\Settings.ahk
#Include *i Classes\ptf.ahk
#Include Classes\errorLog.ahk
#Include Functions\getScriptRelease.ahk
; }

errorLog({state: "empty"})          ; opens today's error log; harmless if already done
```

## `#Include` rules (the thing newcomers break first)

- `#Include '%A_Appdata%\tomshi\lib'` names a **directory**. Per the v2 docs that changes the working directory used by **all subsequent `#Include`s in the current file**. That is why every later include is written relative to lib (`Classes\ptf.ahk`, `Functions\func.ahk`) with no prefix.
- **You cannot write `#Include Classes\Foo.ahk` without that directory line first in the same file.**
- Quotes may be `'` or `"` — both appear. `A_Appdata` == `A_AppData` (identifiers are case-insensitive); don't "fix" either style.
- `*i` ignores a missing file: `#Include *i Classes\ptf.ahk`. Use it for optional dependencies only; required deps must be unprefixed so a missing file fails loudly.
- `SetWorkingDir()` does **not** affect `#Include` (processed pre-execution). `A_ScriptDir` is not used for includes here.
- `; { \\ #Includes` … `; }` are VS Code fold markers (`;` comment + literal `\\`). Keep them; ~200 files use them. Nested blocks use the angle-bracket variant, e.g. `; <checklist funcs>`.

## Cross-script state: everything goes through COM, not globals

`Core Functionality.ahk` is the hub. It registers shared objects into the Running Object Table via `ObjRegisterActive` (`lib\Other\ObjRegisterActive.ahk`), keyed by GUIDs in `CLSID_Objs.__Item`: `prem`, `ae`, `ps`, `UserSettings`, `determineUIA`, `KSA`, `Loading`, `determineActive`, `premSlots`.

```autohotkey
; read one property from Core's live object graph (safe local copy)
game_SEC := CLSID_Objs.loadProp("UserSettings", "game_SEC")
; several at once -> returns a Map keyed by name
vals := CLSID_Objs.loadProp("UserSettings", ["premVer", "Set_UIA_on_reload"])
; write back
CLSID_Objs.writeProp("premSlots", "active", true)
; whole object
uiA := CLSID_Objs.load("determineUIA")
uiA := ""                            ; ALWAYS release the COM pointer
```

Rules that are easy to get wrong:

- `CLSID_Objs` and `ptf` are used **as dictionaries** via `static __Item := Mip(...)/Map(...)`: `CLSID_Objs["prem"]`, `ptf['HotkeylessAHK']`. They are not instances.
- `this()` inside a static method is intentional — it instantiates the class to reach instance members: `ptf().UserSettings.aeVer`, `this().__divHotkey`.
- `Type()` returns `"ComObject"` after anything crosses the boundary, so containers come back unusable. Use `CLSID_Objs.deepClone()` / `loadProp()` instead of touching the raw object.
- Any consumer of Core implicitly requires Core to be running. `CLSID_Objs.checkCoreFunc()` throws `Error("Core Functionality.ahk isn't running.", -2)`; startup code waits with `if !CLSID_Objs.waitCoreFuncs(10) { ... throw TimeoutError(...) }` (see `Support Files\reloadAll.ahk`, `PC Startup\Initialise.ahk`).
- Script-to-script *commands* (not data) use `WM.Send_WM_COPYDATA(...)`, not COM, and the receiver implements a `__remoteStop()` method. That is how `reloadAll.ahk` / `closeAll.ahk` stop timer scripts.
- `A_DetectHiddenWindows` / `SetTitleMatchMode` must be saved and restored around any cross-script window query: `orig := detect()` … `resetOrigDetect(orig)`. Without it, `WinExist("My Scripts.ahk")` silently fails.

## `ptf` — the only acceptable source of paths (`lib\Classes\ptf.ahk`)

`ptf` = "Point to File". Frequently used members:

| Member | Value |
| --- | --- |
| `ptf.rootDir` | install dir, read from `%A_Appdata%\tomshi\installDir` |
| `ptf.lib` | `%A_AppData%\tomshi\lib` |
| `ptf.SupportFiles` `ptf.Backups` `ptf.Logs` `ptf.TimerScripts` `ptf.StreamdeckAHK` `ptf.Icons` `ptf.guiIMG` | repo subfolders under `rootDir` |
| `ptf.ErrorLog` | `rootDir\Logs\Error Logs` — written by `errorLog` |
| `ptf.Checklist` `ptf.textreplace` `ptf.Shortcuts` `ptf.Wiki` | feature folders |
| `ptf.UserProfile` `ptf.LocalAppData` `ptf.ProgFi` `ptf.ProgFi32` `ptf.ProgCommon` | `EnvGet(...)` |
| `ptf.premSETver` `ptf.aeSETver` `ptf.psSETver` `ptf.resolveSETver` | Adobe versions from `UserSettings` |
| `ptf.ImgSearch` + `Premiere` `AE` `Photoshop` `Resolve` `Explorer` `Firefox` `Windows` `VSCodeImage` `Discord` `Slack` `Chatterino` | `ImageSearch` template images |
| `ptf['HotkeylessAHK']` `ptf['settings']` `ptf['Game List']` … | string-keyed entries in `ptf.__Item` |

Also defined in that file: `class browser { VSCode, Firefox, Chrome, Edge }` and `class editors { Premiere, AE, Photoshop, Resolve }`, each entry `{ winTitle, class }`, plus `GroupAdd("Browsers", ...)` / `GroupAdd("Editors", ...)` at file scope. So `WinActive(editors.Premiere.winTitle)` and `WinActive("ahk_group Editors")` are the correct targeting idioms.

Adobe window targeting: `winTitle` is **`ahk_exe`**-based (and switches to `ahk_exe Adobe Premiere Pro (Beta).exe` when `UserSettings.premIsBeta`), `class` is **`ahk_class`**-based. `AE`'s class is **computed**: `"ahk_class AE_CApplication_" SubStr(ptf().UserSettings.aeVer, 2, 4)` — never hardcode `ahk_class AE_CApplication_26.2`; it breaks on every Adobe upgrade.

## `null` — the tri-state return (`lib\Classes\null.ahk`)

```autohotkey
class null {
    __New() {
        throw Error("null cannot be instantiated")
    }
    static ToString() => "null"
}
```

**AHK v2 has no `null` literal.** This `null` is an ordinary **class object**, and objects are always **truthy**. So the natural-looking guard silently misses it:

```autohotkey
;// relying only on this is dangerous
;// if func() is null ahk will just see it as truthy and will continue
if !func() {

;// better way to handle funcs that return null
f := func()
if !f || f == null
```

That block is the file's own doc header — treat it as law: **compare directly, every time.**

- **Test:** `if x = null` / `if x == null` (both spellings are in the repo and both do the job — against an object they resolve to identity, not string comparison). Negate with `!= null`. ~96 comparison sites.
- **Return:** `return null` (~127 sites), concentrated in the editor/transport layer — `Premiere.ahk`, `AdobeRemoteUXP.ahk`, `After Effects.ahk`, `Premiere_UIA.ahk`, plus `bluetooth.ahk`, `explorer.ahk`, `ytdlp.ahk`, `cmd.ahk`, `winGet.ahk`, `getHTML.ahk`.
- **Meaning:** `false` is a real negative answer; `null` is *"nothing was returned / nothing exists here"*. It is **not** obligatory — `false` is fine most of the time; use `null` when the third state lets the caller handle the failure smarter (retry, fall back to `Send`, skip a step) instead of guessing.
- **Not your own functions only:** it's mostly for first-party APIs, not a UXP quirk — UXP never replies with the literal text `"null"`.
- **Guards the repo actually writes**, in rough order of how much they distinguish:

  ```autohotkey
  if resp == null || resp = ""                        ; nothing, or an empty body
  if !selected || selected == null                    ; don't care which kind of nothing
  if IsSet(p) && p != false && p != null              ; care: false and null differ
  if layers != null && layers != false                ; ditto, both must be real values
  ```

- **"Not checked yet" cache:** `static __uxpInstalled := null` (`AdobeRemoteUXP.ahk`, `After Effects.ahk`) — `null` = untested, `true`/`false` = the answer. Reach for this instead of a boolean when the first call is expensive.
- **Deliberately downgraded throws:** `return null ;throw TimeoutError("Timed out while querying Bluetooth devices", -1)` (`bluetooth.ahk`) — the throw is commented out and `null` returned so callers degrade instead of dying. Keep the comment; it records the intent.
- **Never** `new null()` — `__New` throws by design. Never add instance members or treat it as a namespace; it is a sentinel and nothing else. `Type(null)` is `"Class"`, `IsObject(null)` is `true`.
- `null` ≠ *unset*: comparing an unset variable throws `UnsetError`, hence `IsSet(p) && p != null`. Declare a defaulted param (`p := null`) when you want "absent" to be safe to compare.
- Across the COM boundary the repo always writes the belt-and-braces form (`if !saved || saved == null`, `if !playing || playing == null`) rather than a bare `== null`.

## AHK v2 syntax rules that bite

Verified against the installed 2.0.35 runtime — these are compile-time errors, not style:

- **No single-line braced bodies.** `Foo() { return 1 }` is a compile error. Put the `{` at the end of the header line (OTB) and keep every statement on its own line. Same for `try X catch as e { … }` squashed onto one line.
- **Unknown identifiers fail at compile time**, so `null` only exists where `null.ahk` is in scope (via `#Include Classes\null.ahk` or lib autoload). A missing include shows up as "can't compile", not a runtime `null` mismatch.
- **Inside a lambda body or call arguments, `=` reads as a named argument:** `() => (x = null)` is a syntax error, `() => (x == null)` compiles. So `=` comparisons belong in statement position (`if`, or `y := (x = null)`), which is exactly how the repo writes them.
- **`switch` and `if` are statements**, not expressions — no `x := if …`, and no `(switch …)` inside a lambda. Assign first, or return from inside the branches.
- **`StrTitle` exists** on 2.0.x and works — don't "fix" calls to it.
- **`StrReplace`'s 4th positional parameter is `OutputVarCount`, not `Limit`.** `StrReplace(h, "X", "y", 1, &c)` replaces *every* occurrence. To cap replacements pass it by name: `StrReplace(h, "X", "y", , &c, 1)`.
- **`=` / `!=` are case-insensitive** for strings; only `==` / `!==` are case-sensitive.
- **`ProcessClose` wants a PID, not an HWND.** `WinExist()`/`winExt.ExistRegex()` results must go through `WinGetPID()` first — passing a handle silently closes nothing.

## Error handling contract

Log through `errorLog` (`lib\Classes\errorLog.ahk`, `class errorLog extends log`):

```
errorLog(err, optMessage := "", toolCust := false, doThrow := false)
```

- Writes to `ptf.ErrorLog\<YYYY>_<MM>_<DD>_ErrorLog.txt` with a `HH:MM:SS.mmm ` prefix, and to `OutputDebug`.
- Call `errorLog({state: "empty"})` once at startup to create the file and its machine-info header.
- `toolCust` may be `true` (auto tooltip) or `{x: 0, y: 0, time: 3.0, ttip: 2}`.
- `doThrow := true` logs then rethrows — it is the last thing the method does; don't add code after it.

Use the **specific exception classes**, with the stack position and the context value:

```autohotkey
throw TargetError("A path is required or Windows Explorer must be active", -1)
throw TypeError("Incorrect Type in Parameter #1", -1, which)
throw UnsetError("Parameter #1 is unset", -1, this.err)
throw TimeoutError("Timeout waiting for lock on: " objName, -2)
throw Error("cmd.httpGet(): " e.Message, -2)      ; generic: (text, what/pos, Extra)
```

`TargetError` = "expected failure with context" (129 uses / 31 files) and is the default choice. `ValueError`, `UnsetError`, `TypeError`, `MethodError`, `IndexError`, `TimeoutError`, `OSError` cover the rest. The third argument carries the offending value: `Error(text,, Extra)`.

Log-and-continue wrapper used repo-wide:

```autohotkey
errorLog(TargetError("File Doesn't Exist", -1), A_ScriptName "`nLine: " A_LineNumber, {time: 4.0})
errorLog(Error("Handler caught error: " err.Message, err.what, err.Extra), "File: " err.file " | Line: " err.Line)
```

`OnError` is registered **exactly once**, in `Core Functionality.ahk:39` (`OnError(checkRPC)`), which also self-heals the `(0x800706BA) The RPC server is unavailable.` case by running `reloadAll.ahk`. Do not add a second global `OnError` to another script.

Bare `try expr` (swallow and continue) and `try { } catch as e { throw e }` are both idiomatic. Preserve stack position with `-1`/`-2` when rethrowing.

User-facing notifications go through `lib\Classes\notifyExt.ahk`:

```autohotkey
notifyExt.showIfNotExist("myTag", "Title", "Message", "imageres.dll|icon252",,,, true)
notifyExt.deleteIfExist("myTag")
```

Its `options` argument is a mini-DSL: `'dur=4 bc=0x3E0000 bdr=Red show=Fade@250 hide=Fade@250 maxW=400 pos=TR theme=Dark tag=...'`. (`Notify` itself is third-party — `lib\Other\Notify\`, credit in `lib\Other\acknowledgements.md`.)

## Hotkeys, hotstrings, suspend

Real key bindings for this setup mostly live in the **separate HotkeylessAHK project** (`ptf['HotkeylessAHK']`, another repo). The ~76 `Hotkeyless` references in this repo are lifecycle management only (`reset.__resetHotkeyless()`, `Startup.ahk`, `reloadAll.ahk`) — **there is no repo-specific hotkey wrapper class.** Don't invent one.

Declared forms actually used here:

```autohotkey
; 1. label -> expression (dominant author style), scoped by #HotIf
#HotIf WinActive(editors.Premiere.winTitle)
RButton::rbuttonPrem().movePlayhead(, prem.currentSetVer,, {play: "LButton", speed: "XButton2"})

; 2. stacked labels, `!` = Alt, `+` = Shift, `^` = Ctrl, `#` = Win
!1::
!2::
!3::prem.toggleEnabled(, "aud", 1)

; 3. `~` pass-through to the app; `scXXX` scan codes avoid layout issues
~LAlt::__accelDisable(["{Blind}{sc0E9}{LAlt Down}", "{LAlt Up}{Blind}{sc0EA}"], "LAlt")

; 4. `$` forces the hook (needed when the key must still work after being sent)
$!WheelUp::prem.zoomTimeline(false)

; 5. dynamic, at runtime
Hotkey("NumpadDiv", this().__divHotkey, "On")
Hotkey(v, func.Bind(v), "On " options)
try Hotkey(k, "Off")                    ; disable

; 6. raw input, no GUI
ih := InputHook("L2", "{NumpadEnter}")
ih.Start(), ih.Wait()
firstNum := ih.Input
```

- Hotstrings are declared with the `Hotstring()` function, not `::x::` labels, and only in the `textreplace` submodule: `Hotstring("::" value, valuesArr[k+1])`.
- Pausing under a game is done by `Timer Scripts\gameCheck.ahk`, whose timer body is:

  ```autohotkey
  switch this.which {
      case true:  if !WinActive("ahk_group games") { pause.suspend("My Scripts.ahk", false), this.which := false }
      case false: if  WinActive("ahk_group games") { pause.suspend("My Scripts.ahk", true),  this.which := true }
  }
  ```

  `pause.suspend(scriptName, on)` does **not** call AHK's `Suspend` command — it drives the target script's own tray/menu command (`ID_FILE_SUSPEND` 65404) by window message, and reads the current checkmark first so it never toggles by accident. Any script that must not fire while gaming is named here; the game list is `lib\gameCheck\Game List.ahk`.
- Stuck keys: `keys.allUp()` (`lib\Classes\keys.ahk`) sends Up for every scan/virtual code. Exposed on Core's tray menu.
- Long-running scripts must stop their timers on exit: `OnExit(ExitFunc)` checking `ExitReason = "Single" || "Close" || "Reload" || "Error"`.

## Style rules (measured, not guessed)

- **4 spaces**, never tabs, in first-party code. Every tab-indented line in the repo belongs to vendored files (`Premiere_RightClick.ahk`, `JSON.ahk`, `Notify`, `UIA`…).
- **OTB braces** (one-true-brace): `{` closes the header line — `func(a, b) {`, `class foo {`, `if cond {`, `switch x {`. Measured across 259 first-party files: ~1062 OTB definitions and ~2090 OTB control-flow blocks, against ~160 legacy Allman holdouts (mostly `if` conditions that wrapped onto their own line in `menubar.ahk`, `Resolve.ahk`, `switchTo.ahk`, `winGet.ahk`). Don't add new Allman sites and don't mass-reformat the old ones.
- **Assignments are deliberately column-aligned** across consecutive statements, and pairs are joined with a comma continuation:

  ```autohotkey
  UserSettings    := UserPref(, true)
  KSA             := KeyShortAdjust()

  this.err      := err,       this.optMessage := optMessage,
  this.toolCust := toolCust,  this.doThrow    := doThrow,
  ```

- Naming: `camelCase` for functions and instances (`loadProp`, `getScriptRelease`); classes are `PascalCase` **except** the frequently-used singletons, which are lowercase — `ptf`, `prem`, `ae`, `ps`, `keys`, `tool`, `log`, `obj`, `winExt`, `Mip`.
- `__` prefix means internal. It is applied pervasively, including to callable helpers (`__logError`, `__imgVer`, `__setWinTitle`, `__HotkeySet`, `__remoteStop`). Only `__New`, `__Delete`, `__Item`, `__Get`, `__Set`, `__Call` are real metamethods — never invent a new `__`-dunder and expect AHK to honour it.
- Comment markers, exactly:
  - `;//` normal inline comment (~1200 lines)
  - `;//!` **do-not-touch / order-critical** warning — `;//! must be LAST`
  - `;//?` open question or uncertainty
  - `/** ... */` JSDoc above every public class/function; markdown inside is normal (headings, bold, fenced samples, `@param {Type} name desc`, `@returns {Type}`)
  - `@description / @author / @date / @version` header block; `@date` is ISO `YYYY-MM-DD`; per-file version is independent of the release version. It is a `lib\` convention (59/206 lib files vs 5/122 elsewhere) — add it to lib files and long-lived scripts, don't retrofit it onto 5-line Streamdeck button scripts.
- Parameters: defaults everywhere; **skip an optional argument with an empty slot**, not `undefined` — `winExt.ExistRegex(title,,,, true)`, `errorLog(TargetError(...),,, 1)`, `gameCheckGUI(, title, proc)`. `param?` combined with `IsSet()`/`??` for truly absent args: `try getReload := A_Args.Get(1)` … `(getReload ?? false)`.
- Strings: `Format("{} {}", a)` and `StrReplace(hay, needle, repl,,, 1)` are preferred; **concatenation is a space, not a dot** — `ptf.SupportFiles "\reloadAll.ahk"`. Escape a literal backtick as ` `` `. Multi-line templates use continuation sections `( ... )` around `Format`.
- Guards you should reach for: `IsSet()`, `HasProp()` / `HasOwnProp()`, `Type(v) = "Func"`, `IsObject()`, `IsInteger()`, plus `lib\Functions\isBool.ahk` / `checkBool.ahk` / `trueOrfalse.ahk`.
- `switch` variants all appear: `switch this.which { case true: … }`, `switch set_reset, "Off" {`, `switch Type(propName), 0 {`, and subject-less `switch { case InStr(e.Message, "…"): }` for message-matching dispatch.
- `Critical()` is opened and closed by hand in pairs, including inside metamethods: `Critical()` … `Critical("Off")`.
- Tray-menu surgery is index-based and order-sensitive: `A_TrayMenu.Delete("3&")`, `A_TrayMenu.Insert(startingVal "&", text, funcObj)` with a local `__addAndIncrement()`.
- Files are UTF-8 and emoji appear in strings and changelogs. Leave them alone.
- Do not mass-reformat: mixed `'`/`"` include quoting and `A_Appdata`/`A_AppData` are inconsistent by design.

## Repo-local traps

1. `CLSID_Objs["prem"]` and `ptf['HotkeylessAHK']` work because of `static __Item` — a missing key throws `ValueError`, it doesn't return blank.
2. `this()` is not a typo.
3. Every script that reads Core settings needs Core running; handle the throw from `checkCoreFunc()`, don't let it surface as a silent no-op.
4. COM pointers leak unless set to `""`, and containers need `deepClone`.
5. `#Include '%A_Appdata%\tomshi\lib'` first, always, per file.
6. Wrap cross-script window queries in `detect()` / `resetOrigDetect(orig)`.
7. `checklist.ahk` carries the warning *DO NOT RELOAD THIS SCRIPT WITHOUT FIRST STOPPING THE TIMER* — respect it (`lib\checklist\haltChecklist.ahk`).
8. Vendored code is not the author's style: `HotkeylessAHK`, `textreplace`, `Notify` (XMCQCX), `UIA.ahk` (Descolada), `AxAHK` (owhs), `ThioJoe`, `MouseHook` (nperovic). Check `lib\Other\acknowledgements.md` before copying a pattern into first-party code.
9. `lib\Functions\getHotkeys.ahk` / `getHotkeysArr.ahk` are **Adobe keyboard-shortcut-map** readers (KSA), not AHK hotkey enumerators.
10. `Backups\Old Code\` and `releases\**\*.exe` are dead reference material — never a style or logic source.
11. `null` is a truthy object, not a null type — `if !func()` does **not** catch a `null` return; write `f := func()` then `if !f || f == null`.
12. `%APPDATA%\tomshi\lib` is a **junction to this repo's `lib\`** — edits to repo lib files are instantly live for every script that includes them (on next run/reload).
13. `C:\Program Files\AutoHotkey\Compiler\Ahk2Exe.exe` is a v1.1.37 binary; `/Validate` reports "Failed to compile" even for trivial valid scripts. There is no working syntax checker here — verify changes by reading, and never run scripts to test them (AGENTS.md).

## Verifying your change

- Adobe/editor integration needs the UXP panel: `prem` and `ae` derive from `AdobeRemoteUXP` and talk to `PremiereRemote`/`AERemote` over a localhost socket and `http://localhost:<port>/…`. `dockerProject := "premiereremote-uxp"`. Failure codes are in `lib\Classes\constants.ahk` (52–64).
- UIA coordinates are **precomputed** by the resident `Support Files\determineUIA.ahk`, exposed as the `"determineUIA"` COM object. `premUIA_Values.initialise()` returns `false` and `Run`s the script when it isn't up — the caller must then fall back to `Send` or retry, not assume success. Rebuild hook: `premUIA_Values.onRebuild := __rebuildUIA`.
- Restart everything with `Support Files\reloadAll.ahk` (args: `A_Args[1]` = include checklist, `A_Args[2]` = doReset) or `Support Files\closeAll.ahk`. reloadAll closes Core last, reopens Core first, then passes a CLI arg so scripts can tell reload from first run (`Functions\isReload.ahk`).
- Debug with the existing VS Code launch config `.vscode\launch.json` → "AutoHotkey Debug" (`"type": "auto-hotkey"`, runs `${file}`). The second config is ExtendScript/UXP-side debugging.
- After running, check `Logs\Error Logs\<today>_ErrorLog.txt` — it is gitignored, so anything in it is a real finding. Line shape: `` // `WinGetTitle` encountered the following error: "…-- TargetError: Target window not found." | Script: `winget.ahk`, Line Number: 231 ``
- Changelog entries go in `changelog.md`: `# <> Release X.Y.Z - Title`, then `## <Area>`, then `### 📍 function()` and bullets prefixed with the emoji verbs from `releases\emojis.md` — `✏️` added, `✅` fixed, `📋` signature/behaviour change, `=>` for renames.
- Work happens on `dev`; `main` is the released line. Commit messages are short lowercase imperative with identifiers in backticks — no conventional-commit types.
- Never make git commits. Never interact with git.