; { \\ #Includes
#Include '%A_Appdata%\tomshi\lib'
#Include Classes\winget.ahk
#Include Classes\obj.ahk
#Include Classes\explorer.ahk
#Include Classes\Editors\Premiere.ahk
#Include Classes\notifyExt.ahk
#Include Other\Notify\Notify.ahk
#Include GUIs\tomshiBasic.ahk
;

#SingleInstance Ignore

gdrive_backup := "G:\Shared drives\The Boys\9. ASSETS\4. Editor Assets\_Backups\_Project Backups\Tom"
nas_work      := "N:\_Backups\_Project Backups\Tom"

if WinExist(prem.winTitle) || WinExist(prem.class) {
    try {
        path := WinGet.ProjPath()
        defaultDir := path.dir
    } catch {
        ;// same as below
        defaultDir := (WinActive("ahk_exe explorer.exe") && WinActive("ahk_class CabinetWClass")) ? explorer.getPath() : ""
    }
} else {
    defaultDir := (WinActive("ahk_exe explorer.exe") && WinActive("ahk_class CabinetWClass")) ? explorer.getPath() : ""
}
if !projectFolder := FileSelect("D 3", defaultDir, "Select Folder Containing Project Files")
    return
if !DirExist(gdrive_backup) {
    notifyExt.showIfNotExist("backupProjSetOpt",, "Default backup location doesn't exist", 'C:\Windows\System32\imageres.dll|icon77', 'Windows Balloon',, 'dur=6 show=Fade@250 hide=Fade@250 bdr=0xC72424')
    if !backupFolder := FileSelect("D 3", defaultDir, "Select Location you wish to Backup to")
        return
} else {
    backupFolder := gdrive_backup
}

additionalDir := []
nonFootage := []
videosFolder := WinGet.pathU(projectFolder "\..\videos")
projNameFolder := WinGet.pathU(projectFolder "\..")
SplitPath(projNameFolder,, &projName)
loop files videosFolder "\*", "D" {
    if A_LoopFileName != "footage" && A_LoopFileName != "_footage" && A_LoopFileName != "proxies" && A_LoopFileName != "_proxies"
        nonFootage.Push(A_LoopFileName)
}
if nonFootage.Length >= 1 {
    ignoreExit := false
    extraTitle := "Backup Extra Directories"
    extraGUI := tomshiBasic(,, "+resize +MinSize200x150", extraTitle)
    extraGUI.AddText("Section", "Select the video directories you wish to`nadditionally backup.")
    bottomY := ""
    for v in nonFootage {
        xpos := (Mod(A_Index, 9) != 0) ? "xs" : "xs+150" " ys Section"
        onFirst := (A_Index = 1) ? "Section" : ""
        extraGUI.AddCheckbox(xpos " v" StrReplace(v, A_Space, "___") " " onFirst, " \" v)
        if xpos != "xs"
            bottomY := "v" StrReplace(v, A_Space, "___")
    }

    extraGUI.AddButton("xs y+25", "Backup").OnEvent("Click", __doBackupButt.Bind("backup"))
    extraGUI.AddButton("x+5", "Ignore").OnEvent("Click", __doBackupButt.Bind("ignore"))
    extraGUI.AddButton("xs y+5", "Backup All").OnEvent("Click", __doBackupButt.Bind("backupall"))
    extraGUI.AddButton("x+5 Default", "Ignore All").OnEvent("Click", (*) => extraGUI.Destroy())
    extraGUI.Show()
    extraGUI.OnEvent('Close', __determineExit)
    extraGUI.Opt("-Resize")
    WinWaitClose(extraTitle)
    ignoreExit := true
    __doBackupButt(which, *) {
        NamedCtrlValues := extraGUI.Submit()
        for k, v in NamedCtrlValues.OwnProps() {
            switch which {
                case "backup":
                    if !v
                        continue
                    additionalDir.Push(videosFolder "\" StrReplace(k, "___", A_Space))
                case "ignore":
                    if v
                        continue
                    additionalDir.Push(videosFolder "\" StrReplace(k, "___", A_Space))
                case "backupall": additionalDir.Push(videosFolder "\" StrReplace(k, "___", A_Space))
            }
        }
    }
    __determineExit(*) {
        if ignoreExit
            return
        ExitApp()
    }
}

;// folders to backup
autoSaves := ["Adobe After Effects Auto-Save", "Adobe After Effects Auto-Save (Beta)", "Adobe Premiere Pro Auto-Save", "Adobe Premiere Pro Auto-Save (Beta)"]
backFolders := ["Adobe Premiere Pro Audio Previews", "Adobe Premiere Pro Captured and Generated", "AC Footage", "Motion Graphics Template Media", "Premiere Composer Files", "templates", "fills"]
premProjs := []

rootDir := SubStr(folder := WinGet.pathU(projectFolder "\..\"), -1, 1) = "\" ? SubStr(folder, 1, StrLen(folder)-1) : folder
proj := obj.SplitPath(rootDir)

__doBackup(backupFolder, additionalDir) {
    ;// creating necessary destination folders
    __existCreate(dir) {
        if !DirExist(dir)
            DirCreate(dir)
    }
    __existCreate(backupFolder "\" proj.Name)
    backupFolder := backupFolder "\" proj.Name
    __existCreate(backupFolder "\_Additional Assets\auto save")
    __existCreate(backupFolder "\_Additional Assets\proj dirs")

    __existCreate(backupFolder "\_Additional Assets\videos")
    __existCreate(backupFolder "\_Additional Assets\audio\music")
    __existCreate(backupFolder "\_Additional Assets\audio\sfx")
    ; __existCreate(backupFolder "\_Additional Assets\audio\extracted audio")
    __existCreate(backupFolder "\" A_YYYY "-" A_MM "-" A_DD)


    ;// copying project
    loop files projectFolder "\*", 'F' {
        try FileCopy(A_LoopFileFullPath, backupFolder "\" A_YYYY "-" A_MM "-" A_DD "\*.*", true)
    }

    for v in autoSaves {
         if DirExist(projectFolder "\" v)
            try cmd.run(,,, Format('Robocopy "{1}" "{2}" /MIR /R:1', projectFolder "\" v, backupFolder "\_Additional Assets\auto save\" v),, "hide")
    }
    for v in backFolders {
        if DirExist(projectFolder "\" v)
            try cmd.run(,,, Format('Robocopy "{1}" "{2}" /MIR /R:1', projectFolder "\" v, backupFolder "\_Additional Assets\proj dirs\" v),, "hide")
    }

    ;// object mask folders
    loop files projectFolder "\*.prproj" {
        SplitPath(A_LoopFileName,,,, &nameNoExt)
        premProjs.Push(nameNoExt)
    }
    for v in premProjs {
        if DirExist(projectFolder "\" v " Masks")
            try cmd.run(,,, Format('Robocopy "{1}" "{2}" /MIR /R:1', projectFolder "\" v " Masks", backupFolder "\_Additional Assets\proj dirs\" v " Masks"),, "hide")
    }

    loop files rootDir "\videos\*", 'F' {
        try FileCopy(A_LoopFileFullPath, backupFolder "\_Additional Assets\videos\*.*", false)
    }

    /* loop files rootDir "\videos\footage\*", 'F' {
        try FileCopy(A_LoopFileFullPath, backupFolder "\_Additional Assets\videos\*.*", false)
    } */

    /* you don't need to do these manually dumb dumb - if you set `Render Edit in Audition files to:` to `Scratch disk location for Captured Audio` they'll go to `Adobe Premiere Pro Captured and Generated`
    loop files rootDir "\videos\footage\*", 'FR' {
        SplitPath(A_LoopFileFullPath,, &OrigDir,, &filename)
        if filename ~= " Audio Extracted(_\d+)?$" {
            SplitPath(OrigDir, &dir)
            if !DirExist(backupFolder "\_Additional Assets\audio\extracted audio\" dir)
                DirCreate(backupFolder "\_Additional Assets\audio\extracted audio\" dir)
            try FileCopy(A_LoopFileFullPath, backupFolder "\_Additional Assets\audio\extracted audio\" dir "\*.*", false)
        }
    }

    loop files rootDir "\audio\*", 'FR' {
        SplitPath(A_LoopFileFullPath,, &OrigDir,, &filename)
        if filename ~= " Audio Extracted(_\d+)?$" {
            SplitPath(OrigDir, &dir)
            if !DirExist(backupFolder "\_Additional Assets\audio\extracted audio\" dir)
                DirCreate(backupFolder "\_Additional Assets\audio\extracted audio\" dir)
            try FileCopy(A_LoopFileFullPath, backupFolder "\_Additional Assets\audio\" dir "\*.*", false)
        }
    } */

    loop files rootDir "\audio\*", 'F' {
        try FileCopy(A_LoopFileFullPath, backupFolder "\_Additional Assets\audio\*.*", false)
    }

    loop files rootDir "\audio\music\*", 'F' {
        try FileCopy(A_LoopFileFullPath, backupFolder "\_Additional Assets\audio\music\*.*", false)
    }

    loop files rootDir "\audio\sfx\*", 'F' {
        try FileCopy(A_LoopFileFullPath, backupFolder "\_Additional Assets\audio\sfx\*.*", false)
    }

    for v in additionalDir {
        SplitPath(v, &dirName)
        try cmd.run(,,, Format('Robocopy "{1}" "{2}" /MIR /R:1', v, backupFolder "\_Additional Assets\videos\" dirName),, "hide")
    }
}

notifyExt.showIfNotExist("backupProjPreAlert",, 'Your project is being backed up!', 'C:\Windows\System32\imageres.dll|icon249', 'Windows Battery Critical',, 'dur=5 bc=Black show=Fade@250 hide=Fade@250 bdr=Yellow maxW=400')
__doBackup(backupFolder, additionalDir)
if !DirExist(nas_work) {
    finalNotify()
    return
}

__doBackup(nas_work, additionalDir)
finalNotify()
finalNotify() {
    try notifyExt.deleteIfExist("backupProjPreAlert")
    try notifyExt.showIfNotExist("projBackupDone",, 'Your project has finished copying to the backup location!`nDon`'t forget to wait for any uploading processes', 'C:\Windows\System32\imageres.dll|icon281', 'Windows Print complete',, 'dur=4 bc=Black show=Fade@250 hide=Fade@250 bdr=Green maxW=400')
}