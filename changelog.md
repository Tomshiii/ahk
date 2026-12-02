# <> Release 2.21.x - 

## Functions
- ✏️ Added `ae.xY()`; `existsAndActive()`, `__checkDialogueClass()`, `__busyWindows()`

### 📝 `prem {`
- ✏️ Added `selectAllClipsAtCursor()`, `existsAndActive()`
- ✅ Fixed `__focusTimeline()` not using UIA when it was supposed to
- ✅ Fixed `getTimeline()` setting the `timelineYValue` a few pixels off

### 📝 `PremiereRemote`
- ✏️ Added `custom/selectAllClipsAtPlayhead`

### 📝 `ptf {`
- ✏️ Added `ProgCommon`, `ProgCommon32`, `UserProfile`
- 📋 `LocalAppData`/`ProgFi`/`ProgFi32` now use `EnvGet()`
    - These vars are now used more broadly across most scripts

## Other Changes
- ❌ Removed and moved `..\Support Files\Mouse Stuff` => `tomshi-hotkeys` repo