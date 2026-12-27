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
- ✏️ Added `explorer {`; `toggleView()`, `cycleView()`, `goUp()`
- ✏️ Added `getSelectedText()`, `isLocked()`
- ✏️ Add setting `autosave_ae_bg_save` to choose whether `autosave.ahk` saves `After Effects` in the background
    - Adjustable in `settingsGUI()`
- ✏️ Added `BT {`
    - Added `getBattery()`, `getDeviceTable()`
    - Moved `WinGet.isBluetoothConnected()` => `BT.isConnected()`
- ✅ Fixed `premUIA_Values {` failing to determine the `Project` window (*in Premiere 27.1+*)
- ✅ Fixed `switchTo.windowSpy()` not refocusing `Window Spy` if already open
- ✅ Fixed `startup().monitorAlert()` failing to add new monitors
- 📋 `ffmpeg().all_XtoY()` now shows `Notify` progress bars
- 📋 `clip.search()` now accepts parameter `searchString`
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

## Other Changes
- ❌ Removed and moved `..\Support Files\Mouse Stuff` => `tomshi-hotkeys` repo
- ✏️ Added `toggle-hidden.ahk`/`toggle-hidden.ps1`
- 📋 `Initialise.ahk` scripts now use `isLocked()` to ensure they don't attempt to load before the system has been unlocked
- 🔄 Updated `ThioJoe` submodule