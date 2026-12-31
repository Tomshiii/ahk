; { \\ #Includes
#Include '%A_Appdata%\tomshi\lib'
#Include Classes\cmd.ahk
#Include Other\JSON.ahk
; }

try a1 := A_Args.Get(1)
try a2 := A_Args.Get(2)
rebuildAE    := (a1 ?? true)
incrementVer := (a2 ?? false)
;// CLI args arrive as strings, so "false"/"0" must be read as false
if rebuildAE is String
    rebuildAE := (rebuildAE = "false" || rebuildAE = "0") ? false : true
if incrementVer is String
    incrementVer := (incrementVer = "true" || incrementVer = "1") ? true : false

;// build the UXP version of PremiereRemote (.ccx) from my local install
uxpPluginLoc  := A_AppData "\Adobe\UXP\Plugins\External\PremiereRemote-uxp"
uxpInstallLoc := uxpPluginLoc "\client"
ccxLoc        := ptf.rootDir "\Backups\Adobe Backups\Premiere\PremiereRemote\uxp\build\"
ccxName       := "de.sebinside.premiereremote_premierepro.ccx"
aeCcxLoc      := ptf.rootDir "\Backups\Adobe Backups\After Effects\AERemote\UXP\build\"
aeCcxName     := "de.sebinside.aeremote_ae.ccx"
sevenZipExe   := ptf.ProgFi "\7-Zip\7z.exe"
if !DirExist(uxpInstallLoc)
    throw TargetError("Couldn't find the local UXP PremiereRemote client folder`n" uxpInstallLoc)
metaFile := ccxLoc "ccx.version"   ;// last version I actually shipped


cmd.run(,,, "pnpm run host:premiere", uxpInstallLoc)

mani := JSON.parse(FileRead(uxpInstallLoc "\manifest.json"))
last := FileExist(metaFile) ? Trim(FileRead(metaFile), " `t`r`n") : "4.0.0"
split := StrSplit(last, ".")
mani["version"] := incrementVer ? split[1] "." split[2] "." (split[3] + 1) : last

localPath := WinGet.pathU(ptf.rootDir "\..\PremiereRemote\client")
try {
    FileDelete(uxpInstallLoc "\manifest.json")
    FileDelete(localPath "\manifest.json")
}
catch as e {
    throw e
}
premManifest := json.stringify(mani)
FileAppend(premManifest, uxpInstallLoc "\manifest.json")
FileAppend(premManifest, localPath "\manifest.json")
if incrementVer {
    try FileDelete(metaFile)
    ;// if the delete failed, appending would double the version ("4.0.04.0.1")
    ;// and next run's split[3] + 1 would silently ship a bogus number
    if FileExist(metaFile)
        throw TargetError("Couldn't delete the ccx.version file`n" metaFile)
    FileAppend(mani["version"], metaFile)
}
if !FileExist(sevenZipExe)
    throw TargetError("7-Zip not found at:`n" sevenZipExe)

RunWait(ptf.Backups "\Adobe Backups\Premiere\PremiereRemote\uxp\replaceAndReset.ahk")

;// premiere ccx
zipCCX(ccxLoc, ccxName)

if !rebuildAE
    ExitApp()

;// AERemote ccx - same client, different manifest, so this has to come after Premiere is built
;// remember the original values so they can be put back afterwards
orig := Map(
    "id",         mani["id"],
    "name",       mani["name"],
    "minVersion", mani["host"]["minVersion"],
    "app",        mani["host"]["app"]
)
manifestPath := uxpInstallLoc "\manifest.json"

setManifest(m) {
    try FileDelete(manifestPath)
    FileAppend(json.stringify(m), manifestPath)
}

try {
    mani["id"]                := "de.sebinside.aeremote"
    mani["name"]              := "AERemote"
    mani["host"]["minVersion"] := "27.0"
    mani["host"]["app"]       := "aftereffects"
    setManifest(mani)
    zipCCX(aeCcxLoc, aeCcxName)
}
finally {
    ;// always restore, even if the zip failed
    mani["id"]                 := orig["id"]
    mani["name"]               := orig["name"]
    mani["host"]["minVersion"] := orig["minVersion"]
    mani["host"]["app"]        := orig["app"]
    setManifest(mani)
}




/**
 * Zips the current manifest.json, build and icons from the UXP client folder into a .ccx
 * @param {String} outDir the folder the .ccx gets written to (created if needed)
 * @param {String} outName the .ccx file name
 */
zipCCX(outDir, outName) {
    global sevenZipExe, uxpInstallLoc
    if !DirExist(outDir)
        DirCreate(outDir)
    if FileExist(outDir outName)
        FileDelete(outDir outName)
    c := '"' . '"' sevenZipExe '" a -tzip "' outDir outName '" manifest.json build icons' . '"'
    exitObj := cmd.run(, true,, c, uxpInstallLoc, "Hide")
    if exitObj.exitCode != 0
        throw MethodError("7z failed building " outName ", exitcode: " exitObj.exitCode)
    if !FileExist(outDir outName)
        throw TargetError("Failed to build " outName)
}