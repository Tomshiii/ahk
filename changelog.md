# <> Release 2.22.0 - Basic Localisation Support
This release brings along some basic localisation support for *most* `AE`/`Premiere`/`Photoshop` functions by making use of `Localisation Strings` wherever possible (especially for `UIA` calls). I cannot guarantee that this localisation support extends throughout the entirety of my entire repo outside of `AE`/`Premiere`/`Photoshop`, but most functions should now work regardless of which language `AE`/`Premiere`/`Photoshop` is currently using.

## AxAHK
This release contains two updated GUIs using the [`AxAHK`](<https://github.com/owhs/AxAHK>) library to offer a more sleek, modern appearance, as well as bringing newer more advanced features.

### 📍 settingsGUI()
A completely overhauled settings menu allows the user to more easily update the countless options contained within my repo. Tooltips will automatically update as the user adjusts the various settings ensuring that the options are clearer than ever.
Give it a try!  

<img src="https://github.com/user-attachments/assets/3427683c-f3cf-4c41-bee0-955cf681e2de" width="500"/>
<img src="https://github.com/user-attachments/assets/93bedd03-6921-4a19-923d-d0a06557232f" width="500"/>

### 📍 mult-dl
My yt-dlp downloader script has been completely reimagined to offer a more streamlined user experience.  
- The `exe` file will now install the script as if it was a native windows app
- `yt-dlp`/`deno`/`ffmpeg` will now all be downloaded and installed automatically and contained within the programs installation directory. This means the user no longer needs to install `chocolatey` and maintain their own versions of these utilities
- There is now a `console` tab that will allow the user to check what exactly the program is doing at any given time and allow them to see any errors that may occur

<img src="https://github.com/user-attachments/assets/670fbc9a-6189-4a62-b4c8-98a797df04c9" width="360"/>
<img src="https://github.com/user-attachments/assets/ccf11ae5-dec1-412e-a7a6-812e2511bf01" width="360"/>
<img src="https://github.com/user-attachments/assets/0d58400b-d917-4d4b-a57b-04cf0988a4c4" width="360"/>

## Functions
- ✏️ Added `AdobeDict {`, `PluginDict {`
    - Added `premDict {`/`aeDict {`/`psDict` that all feed into `AdobeDict {`
    - Added `premPluginDict_Universe {` that feeds into `premDict {`
- ✏️ Added `getSelectedText()`, `isLocked()`
- ✏️ Add setting `autosave_ae_bg_save` to choose whether `autosave.ahk` saves `After Effects` in the background
    - Adjustable in `settingsGUI()`
- ✏️ Added `BT {`
    - Added `getBattery()`, `getDeviceTable()`
    - Moved `WinGet.isBluetoothConnected()` => `BT.isConnected()`
- ✅ Fixed `premUIA_Values {` failing to determine the `Project` window (*in Premiere 27.1+*)
- ✅ Fixed `unzip()` creating the parent folder instead of the extraction target
- ✅ Fixed `ytdlp().reencode()` deleting the source file without verifying the reencode succeeded
- ✅ Fixed `UserPref.dark_mode` being overwritten by the raw ini value directly after being defined
- ✅ Fixed various scripts handing `ProcessClose()` `hwnd` values instead of PIDs (`closeAll.ahk`, `reloadAll.ahk`, `Multi-Instance Close.ahk`)
- ✅ Fixed `getCCXVersion()` returning `false` instead of `""` on timeout
- 📋 `cmd.result()` now accepts parameter `timeout`
- 📋 Changed `USB.isUSBConnected()` => `USB.isConnected()`

### 📝 `prem {`
- ❌ Removed `__getlayerTopBottom()`
- ✏️ Added `premDict {`
- ✏️ Added `selectAllClipsAtCursor()`, `existsAndActive()`, `setAllTracksTargeted()`
- ✅ Fixed `getTimeline()` setting the `timelineYValue` a few pixels off
- ✅ Fixed `__retrieveAudLayerIndex()` compatibility with Premiere v27.1 after UIA changes
- ✅ Fixed `deletePreviews()` no longer working
- ✅ Fixed `setRnderRplcCheckBoxes()` potentially failing to find the checkboxes
- ✅ Fixed incorrect function naming causing `__ensureChecked()` to potentially hang and eventually throw on first boot
- ✅ Fixed `disableDirectManip()` leaving `DirectManipulation` class values untouched when an error occurs
- ✅ Fixed `thumbScroll()` calling an undefined coordinate check
- ✅ Fixed `dismissWarning()` clicking while modifier keys are still held
- ✅ Fixed `dragSourceMon()` comparing a file path against a window title
- 📋 `__getlayerMid()` now uses `__getPixelRegion()` to more accurately determine values across different Premiere versions
- 📋 `toggleLayerButtons()` will now call `Invoke()` on buttons when possible
- 📋 `toggleEnabled()` parameter `offset` now accepts `"settings"`
    - Can be adjusted in `settingsGUI()`

📍 `__focusTimeline()`
- ✅ Fixed not using UIA when it was supposed to
- ✅ Fixed function compatibility with Premiere v27.1 after UIA changes

📍 `renderProjectSelection()`
- 📋 Now accepts parameter `importAsPngSeq`
- ✅ Fixed function using an incorrect value for `importAsStills` UXP parameter

### 📝 `ae {`
- ✏️ Added `aeDict {`
- ✏️ Added `existsAndActive()`, `__checkDialogueClass()`, `__busyWindows()`
- ✅ Fixed `__checkTimelineValues()` skipping every `Y` coordinate and reporting stale success
- ✅ Fixed `__setTimelineValues()` leaving input blocked when `UIA` elements can't be found
- ✅ Fixed `isClipSelected()` returning `true` when the remote call fails
- ✅ Fixed `isToolSelected()` throwing when `After Effects` isn't open

### 📝 `ps {`
- ✏️ Added `psDict {`

### 📝 `PremiereRemote`
- ✏️ Added `custom/`; `selectAllClipsAtPlayhead()`, `isTrackTargeted()`, `toggleTrackTargeted()`, `setAllTracksTargeted()`
- ✅ Fixed `trackLocks/toggleTrackLocks()` using incorrect indexes
- 📋 Various functions now take into consideration locked tracks *(in Premiere 27.1+)*
- 📋 `matchSelectedClipsToLowestTrack()` now accepts parameter `startMode`

📍 `addMatchedAdjustmentLayer()`
- ✅ Fixed adjustment layers potentially being a frame short in sequences with a framerate other than 29.97
- 📋 Can now add adjustment layers at the desired path if they don't already exist *(in Premiere 27.1+)*

### 📝 `AERemote`
- ️️✏️ Added `custom/`; `setSelectedKeyInterpolation()`
- ✅ Fixed `UXP` extension silently erroring during load

### 📝 `ptf {`
- ✏️ Added `ProgCommon`, `ProgCommon32`, `UserProfile`, `StreamdeckAHK`
- 📋 `LocalAppData`/`ProgFi`/`ProgFi32` now use `EnvGet()`
    - These vars are now used more broadly across most scripts

### 📝 `explorer {`
- ✏️ Added `toggleView()`, `cycleView()`, `goUp()`
- ✅ Fixed `cancelSearch()` passing `false` into `__getUIAautoID()` and throwing
- ✅ Fixed `selectFileInOpenWindow()` returning `""` on success

### 📝 `winGet {`
- ✅ Fixed `ProjClient()` crashing with an unset variable when only `After Effects` is open
- ✅ Fixed `PID()` passing `excludeText` into the `excludeTitle` slot
- ✅ Fixed `ignoreExplorerRegex`'s trailing `|` excluding every explorer window
- ✅ Fixed `WinMonitor()` treating `isFullscreen()`'s `null` return as truthy

### 📝 `KSA {`
- ✅ Fixed `userShortcutFile` potentially being used while unset
- ✅ Fixed the `After Effects` branch reading `UserSettings.premVer`

### 📝 `ffmpeg {`
- ✅ Fixed `trim()` deleting the original file before verifying `ffmpeg` succeeded
- ✅ Fixed `merge_audio_video()` attempting to write its output over its own input
- ✅ Fixed `volume()`/`loudnorm()`/`dynaudnorm()` deleting originals that failed to process
- 📋 `all_XtoY()` now shows `Notify` progress bars

### 📝 `clip {`
- ✅ Fixed `search()` discarding its `&` escaping before building the url
- 📋 `search()` now accepts parameter `searchString`

### 📝 `adobeXML {`
- ✅ Fixed `__generateAHKkeys()` looping forever when a `+` survives clearing
- ✅ Fixed `__wrapKey()` early-returning for every non-`F` key
- ✅ Fixed `__psBuildHotkey()` dropping modifiers and duplicating keys

### 📝 `Move {`
- ✅ Fixed `Adjust()` reading an unset variable instead of its `window` parameter
- ✅ Fixed `winCenter()` comparing a monitor object against an integer

### 📝 `tool {`
- ✅ Fixed `Cust()` early-returns skipping the mouse/`ListLines` restore
- ✅ Fixed the per-call `darkMode` option permanently restyling every tooltip

### 📝 `switchTo {`
- ✅ Fixed `windowSpy()` not refocusing `Window Spy` if already open
- ✅ Fixed `GroupAdd()` passing window-exclusion text into the wrong parameter
- ✅ Fixed input being left blocked when `__explorerToggleFullscreen()` errors

### 📝 `startup {`
- ✅ Fixed `monitorAlert()` failing to add new monitors
- ✅ Fixed update prompt checkboxes never actually persisting their values
- ✅ Fixed adobe version overrides being written to a cloned copy of `UserSettings`
- ✅ Fixed `checkVersJSON()` being permanently blocked when its tracking ini key is missing
- ✅ Fixed the tray menu blocking startup for up to 2 seconds

### 📝 `discord {`
- 📋 `DMs()` can now invoke the action no matter how scrolled the user is in their server list

📍 `Unread()`
- ✅ Fixed `"servers"` failing to find the currently selected server and throwing
- ✅ Fixed `"channels"` throwing if the user is in any of the other options (ie. `Friends`/`Shop`/etc)

## Other Changes
- ❌ Removed and moved `..\Support Files\Mouse Stuff` => `tomshi-hotkeys` repo
- ✏️ Added `toggle-hidden.ahk`/`toggle-hidden.ps1`
- ✅ Fixed `installGUI.ahk` treating an unfinished `CopyHere()` extraction as complete
- 📋 `Initialise.ahk` scripts now use `isLocked()` to ensure they don't attempt to load before the system has been unlocked
- 🔄 Updated `ThioJoe` submodule

🔗 `autosave.ahk`
- ✅ Fixed `autosave.ahk` missing `(Beta)` exe names when checking dialogue classes
- ✅ Fixed `After Effects` potentially being left fully transparent after a background save