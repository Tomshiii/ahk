# <> Release 2.21.x - 

## Functions

### 📝 `prem {`
- ✏️ Added `selectAllClipsAtCursor()`
- ✅ Fixed `__focusTimeline()` not using UIA when it was supposed to

### 📝 `PremiereRemote`
- ✏️ Added `custom/selectAllClipsAtPlayhead`

### 📝 `ptf {`
- ✏️ Added `ProgCommon`, `ProgCommon32`, `UserProfile`
- 📋 `LocalAppData`/`ProgFi`/`ProgFi32` now use `EnvGet()`
    - These vars are now used more broadly across most scripts

## Other Changes
- ❌ Removed and moved `..\Support Files\Mouse Stuff` => `tomshi-hotkeys` repo