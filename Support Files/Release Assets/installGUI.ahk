/************************************************************************
 * @description This script is the file that gets turned into the release.exe that is sent out as a release
 * @author tomshi
 * @date 2026/12/30
 * @version 1.2.5
 ***********************************************************************/
#Requires AutoHotkey v2.0
;// anything labelled as "yes.value" gets replaced during `generateUpdate.ahk`
;// setting up
SetWorkingDir(A_ScriptDir) ;! A_ScriptDir in this case is the users install location
A_ScriptName := "yes.value - Tomshi Installer"
;@Ahk2Exe-SetMainIcon E:\Github\ahk\Support Files\Icons\myscript.ico
;@Ahk2Exe-SetCompanyName Tomshi
;@Ahk2Exe-SetCopyright Copyright (C) 2025
;@Ahk2Exe-SetDescription Installer file for Tomshi's ahk github repo

;// setting version
;@Ahk2Exe-SetVersion yes.value

;// initiate GUI instance
instance := installGUI()
instance.Show('w' instance.TotalWidth " Center")


class installGUI extends Gui {
    __New() {
        this.ahkPath := this.__findAHK()
        if !this.ahkPath {
            throw MemberError("AHK is not installed.")
        }
        this.WorkDir := (StrLen(A_WorkingDir) = 3 && SubStr(A_WorkingDir, 2, 2) = ":\") ? SubStr(A_WorkingDir, 1, 1) ":" : A_WorkingDir
        super.__New("+Resize +MinSize100x170 -MinimizeBox -MaximizeBox", "Install Tomshi AHK")
        SetTimer(() => this.Opt("-Resize"), -10)
        this.SetFont("S11")
        ;nofocus
        this.AddButton("Default X8 Y0 w0 h0", "_")

        ;from `C:\Program Files\AutoHotkey\UX\ui-setup.ahk`
        DllCall('uxtheme\SetWindowThemeAttribute', 'ptr', this.hwnd, 'int', 1 ; WTA_NONCLIENT
                    , 'int64*', 3 | (3<<32), 'int', 8) ; WTNCA_NODRAWCAPTION=1, WTNCA_NODRAWICON=2
        this.AddText('x0 y0 w' this.TotalWidth ' h60 ' this.TitleBack)
        this.Add("Text", "X105 y16 " this.TitleFore " " this.TitleBack " Section W250 H35 vTopText Center", "Install Tomshi's AHK Scripts.`nPlease select your installation directory.`n")
        this.AddText('x-4 y60 w' this.TotalWidth+4 ' h125 0x1000 -Background Section')

        ;// buttons for later - need to be after the BG section above or the buttons will be invisible after moving them until the user hovers over them
        this.AddButton("x0 y0 w0 h0 Hidden vInstallingButton", "Installing")
        this.AddButton("x0 y0 w0 h0 Hidden vEmptyDir", "Change Dir")
        ;// rest of GUI
        this.AddText("xs+25 ys+20 Section", "Choose Installation Directory:")
        try tryRead := (FileExist(this.prevInstall)) ? FileRead(this.prevInstall) : ""
        catch {
            tryRead := ""
        }
        opt := (FileExist(this.prevInstall) && (DirExist(tryRead))) ? "+Disabled" : ""
        if !opt && this.isPatcher = true {
            throw TargetError("Previous install not detected. Please try the full installer.")
        }
        if opt   ;// existing install detected: lock to it
            this.InstallDir := RTrim(tryRead, "\") "\"
        this.AddEdit("-Wrap ReadOnly r1 vInstallDir w300 " opt, (!opt) ? this.InstallDir : tryRead)
        this.AddButton("x+10 yp-2 vChangeDir " opt, "Change Dir").OnEvent("Click", (*) => this.__changeDir())
        this.AddButton("y+5 xp+21 w65 vInstallButton", "Install").OnEvent("Click", (*) => this.__Install())
        ; SendMessage(0x160C,, true, this["InstallButton"].hwnd, this) ; BCM_SETSHIELD := 0x160C
        this.AddProgress("Smooth xs yp+3 w300 vProgress Section")

        ;// moving temp buttons over current buttons for use later
        __changeMove("InstallButton", "InstallingButton")
        __changeMove("ChangeDir", "EmptyDir")
        __changeMove(whichPos, whichMove) {
            this[whichPos].GetPos(&x, &y, &width, &height)
            this[whichMove].Move(x, y, width, height)
        }
    }

        TitleBack  := 'BackgroundWhite'
        TitleFore  := 'c3F627F'
        TotalWidth := 450

        ahkPath       := false
        InstallDir    := (StrLen(A_WorkingDir) = 3 && SubStr(A_WorkingDir, 2, 2) = ":\") ? SubStr(A_WorkingDir, 1, 1) ":\Tomshi AHK\" : A_WorkingDir "\Tomshi AHK\"
        WorkDir       := ""
        progress      := 0
        isDetected    := false
        settingsDir   := A_MyDocuments "\tomshi\"
        libRootDir    := A_AppData "\tomshi\"
        prevVer       := false
        prevInstall   := this.libRootDir "\installDir"
        prevInstallLoc := ""
        isPatcher := false

        hasAttempted  := false

        tempLog := A_Temp "\tomshi\" A_YYYY "_" A_MM "_" A_DD "_log.txt"

        /** this function handles the user changing the chosen installation directory */
        __changeDir(*) {
            if !changeDir := FileSelect("D2", this.InstallDir, "Select Installation Directory")
                return
            this.InstallDir := changeDir
            this["InstallDir"].Text := changeDir
        }

        /** this function handles adding the edit box to display the logs as well as increasing the height of the gui */
        __addLogEditBox() {
            this.GetPos(&posX, &posY, &posWidth, &posHeight)
            this.Move(posX, posY, posWidth, posHeight+100)
            this.AddEdit("ReadOnly Multi BackgroundWhite -Wrap w400 h100 xs ys+48 vLogEdit")
        }

        /**
         * this function handles adding an entry to the log edit box.
         * @param {String} entry the text you wish to add to the top of the log edit box. Simply add your entry, do not include the beginning time or any "//"
         */
        __addLogEntry(entry) {
            beginning := A_Hour ":" A_Min ":" A_Sec " // "
            this["LogEdit"].value := (this["LogEdit"].value = "") ? beginning entry : beginning entry "`n" this["LogEdit"].value
            SplitPath(this.tempLog,, &tempdir)
            if !DirExist(tempdir)
                DirCreate(tempdir)
            FileAppend(beginning entry "`n", this.tempLog)
        }

        /**
         * this function sets the value of the progress bar
         * @param {Integer} amount the number value you wish to set the progress bar to
         * @param {Boolean} [relative=false] determine whether you wish to relatively set the value or hard set it to your defined value
         */
        __setProgress(amount, relative := false) {
            this["Progress"].value := (relative = true) ? this["Progress"].value + amount  : amount
        }

        /** this function swaps the `Install` & `ChangeDir` buttons between ones that have `OnEvent` set and one that doesn't. Each subsequent call will swap them again */
        __changeInstallButton(which := true) {
            switch which {
                case false:
                    this["InstallingButton"].Opt("Hidden")
                    this["InstallButton"].Opt("-Hidden")

                    this["EmptyDir"].Opt("Hidden")
                    this["ChangeDir"].Opt("-Hidden")
                default:
                    this["InstallButton"].Opt("Hidden")
                    this["InstallingButton"].Opt("-Hidden")

                    this["ChangeDir"].Opt("Hidden")
                    this["EmptyDir"].Opt("-Hidden")
            }
            sleep 100
        }

        /** this function handles including the files in the .exe as well as extracting them when the user runs the installation process */
        __installDump(patch := false) {
            this.__addLogEntry(Format("extracting ``{}``", "yes.value.zip"))
            if patch = true {
                if !DirExist(A_Temp "\tomshi\yes.value")
                    DirCreate(A_Temp "\tomshi\yes.value")

                FileInstall("E:\Github\ahk\releases\release\yes.value.zip", A_Temp "\tomshi\yes.value.zip", 1)
                return
            }
            FileInstall("E:\Github\ahk\releases\release\yes.value.zip", this.WorkDir "\yes.value.zip", 1)
        }

        /** this function handles deleting the left over files from installation */
        __deleteInstallFiles() {
            __after(name) {
                this.__addLogEntry("deleting ``" name "``")
            }
            __after("yes.value.zip")
            if FileExist(this.WorkDir '\yes.value.zip')
                FileDelete(this.WorkDir '\yes.value.zip')
            __after("nodejs.msi")
            if FileExist(this.InstallDir '\nodejs.msi')
                FileDelete(this.InstallDir '\nodejs.msi')
            sleep 100
        }

        /**
         * This function creates a comObject to unzip a folder.
         * @link Original function from @MiM in ahk discord: https://discord.com/channels/115993023636176902/1068688397947900084/1068710942327722045 (link may die)
         * @param {String} zipPath the path location of a zip folder you wish to unzip
         * @param {String} unzippedPath the path location you wish the contents of the zip folder to get extracted. If this directory does not already exist, it will be created.
         * @return {Boolean} On success this function will return `true`.
         */
        __unzip(zipPath, unzippedPath) {
            SplitPath(zipPath,,, &checkZipPathExt)
            if checkZipPathExt != "zip" {
                this.__exit()
                throw TypeError("Requested folder is not a ZIP folder", -2, zipPath)
            }
            ; Ensure destination directory exists
            if !DirExist(unzippedPath)
                DirCreate(unzippedPath)

            ; Shell COM needs fully resolved, backslash paths and the dirs to already exist
            zipPath       := RTrim(zipPath, "\")
            unzippedPath  := RTrim(unzippedPath, "\")

            psh := ComObject("Shell.Application")

            zipFolder := psh.Namespace(zipPath)
            if !IsObject(zipFolder) {
                this.__exit()
                throw TargetError("Shell could not open zip path: " zipPath, -1)
            }

            destFolder := psh.Namespace(unzippedPath)
            if !IsObject(destFolder) {
                this.__exit()
                throw TargetError("Shell could not open destination path: " unzippedPath, -1)
            }

            destFolder.CopyHere(zipFolder.Items(), 4|16)

            ;// copyHere is async - wait for extraction to complete
            complete := false
            loop 60 {
                sleep 500
                if psh.Namespace(unzippedPath).Items().Count >= zipFolder.Items().Count {
                    complete := true
                    break
                }
            }

            return complete
        }

        __patchInstall() {
            try RunWait(this.prevInstallLoc "\Support Files\closeAll.ahk 1 " A_ScriptName)
            if !DirExist(A_Temp "\tomshi\yes.value") {
                this.__exit()
                throw TargetError("Patch files not extracted to temp: " A_Temp "\tomshi\yes.value", -1)
            }
            patchDir := A_Temp "\tomshi\yes.value"
            this.__addLogEntry("unzipping release contents - this may take a while")
            if this.__unzip(A_Temp "\tomshi\yes.value.zip", patchDir) != true {
                try DirDelete(A_Temp "\tomshi\yes.Value", true)
                try FileDelete(this.InstallDir "\yes.value.zip")
                this.__setProgress(100)
                this["Progress"].opt("CRed")
                this.__exit()
                throw(Error("Unable to Unzip install files. Please try the installation again.", -1))
            }
            this.__setProgress(40)
            if !this.nodeInstalled() && !FileExist(patchDir "\yes.value\nodejs.msi") {
                this.__exit()
                throw TargetError("Node is not installed and installer cannot be found. Try the full installer.")
            }
            if !this.nodeInstalled() && FileExist(patchDir "\yes.value\nodejs.msi") {
                if !this.__installNode(patchDir "\yes.value\nodejs.msi")
                    throw Error("Installing NodeJS failed. Please try the installation again.", -1)
            }
            this.__setProgress(50)
            if FileExist(patchDir "\yes.value\nodejs.msi")
                FileDelete(patchDir "\yes.value\nodejs.msi")
            loop files patchDir "\*", "FD" {
                this.__addLogEntry("moving: " A_LoopFileName)
                if A_LoopFileName = "lib" {
                    if DirExist(A_Appdata "\tomshi\lib")
                        DirMove(A_Appdata "\tomshi\lib", A_Appdata "\tomshi\lib_old", 2)
                    DirMove(A_LoopFileFullPath, A_Appdata "\tomshi\lib", 2)
                    continue
                }
                SplitPath(A_LoopFileFullPath, &name, &dir)
                (InStr(A_LoopFileAttrib, "D")) ? DirMove(A_LoopFileFullPath, this.InstallDir "\" name, 2) : FileMove(A_LoopFileFullPath, this.InstallDir "\" name, true)
            }
            this.__setProgress(60)
            this.__baselineSettings()
            this.__setProgress(70)
            this.__runCoreFunc()
            this.__setProgress(80)
            this.__installPremRemote()
            this.__setProgress(90)
            this.__adjustVersion()

            try DirDelete(A_Temp "\tomshi", true)
            if DirExist(A_Appdata "\tomshi\lib_old")
                try DirDelete(A_Appdata "\tomshi\lib_old", true)

            ;//! finished
            this.__setProgress(100)
            this["Progress"].opt("CLime")
            try FileDelete(A_AppData "\tomshi\installing")
            this.Destroy()
            return
        }


        __exit() {
            __delIfExist(path) {
                if FileExist(path)
                    try FileDelete(path)
            }
            switch this.prevVer {
                case false: __delIfExist(A_Appdata "\tomshi\version")
                default:
                    __delIfExist(A_Appdata "\tomshi\version")
                    FileAppend(this.prevVer, A_Appdata "\tomshi\version")
            }
            switch this.prevInstallLoc {
                case "": __delIfExist(A_Appdata "\tomshi\installDir")
                default:
                    __delIfExist(A_Appdata "\tomshi\installDir")
                    FileAppend(this.prevInstallLoc, A_Appdata "\tomshi\installDir")
            }
            if DirExist(A_Appdata "\tomshi\lib_old") {
                if DirExist(A_Appdata "\tomshi\lib")
                    try DirDelete(A_Appdata "\tomshi\lib", true)
                DirMove(A_Appdata "\tomshi\lib_old", A_Appdata "\tomshi\lib", 2)
            }
            try FileDelete(A_AppData "\tomshi\installing")
        }

        /** this function handles the entire install sequence of the installer */
        __Install(*) {
            if !A_Is64bitOS {
                MsgBox("The current system isn't an x64 system. These scripts require a 64bit version of windows.", "64bit Required", "4112")
                return
            }
            if !this.dockerInstalled() {
                MsgBox("Docker Desktop wasn't found. The PremiereRemote UXP plugin can't be installed without it.`n`nPlease install docker and try again.", "Docker required", "4112")
                return
            }
            loop {
                if !WinExist("ahk_exe Adobe Premiere Pro.exe") && !WinExist("ahk_exe Adobe Premiere Pro (Beta).exe") && !WinExist("ahk_exe AfterFX.exe") && !WinExist("ahk_exe AfterFX (Beta).exe")
                    break
                userResponse := MsgBox("Installation of UXP plugin cannot continue while Premiere/After Effects is open.`nPlease close Premiere to continue.", "Premiere is Open", "262161")
                if userResponse = "Cancel"
                    return
                continue
            }
            if DirExist(A_Temp "\tomshi")
                DirDelete(A_Temp "\tomshi", true)
            if !DirExist(A_AppData "\tomshi")
                DirCreate(A_AppData "\tomshi")
            if FileExist(A_Appdata "\tomshi\version") {
                readVer := FileRead(A_Appdata "\tomshi\version")
                switch {
                    case InStr(readVer, "beta"):  readVer := StrReplace(readVer, "beta", "-b.")
                    case InStr(readVer, "alpha"): readVer := StrReplace(readVer, "alpha", "-a.")
                    case InStr(readVer, "pre"):   readVer := StrReplace(readVer, "pre", "-p.")
                }
                this.prevVer := readVer
                compareVers := VerCompare(this.prevVer, "yes.value")
                switch {
                    case (compareVers > 0): ;// installed version is newer
                        throw PropertyError("Installed version is already newer.")
                    case (compareVers = 0):
                        if !FileExist(A_AppData "\tomshi\installing")
                            throw PropertyError("This version is already installed.")
                }
                FileDelete(A_Appdata "\tomshi\version")
            }
            FileAppend("", A_AppData "\tomshi\installing")
            FileAppend("yes.value", A_Appdata "\tomshi\version")
            try this.prevInstallLoc := FileRead(this.prevInstall)
            catch {
                this.prevInstallLoc := ""
            }
            installDirExist := (DirExist(this.prevInstallLoc) = true) ? true : false
            if FileExist(A_Appdata "\tomshi\installDir") {
                FileDelete(A_Appdata "\tomshi\installDir")
            }
            installPathStr := (SubStr(this.InstallDir, -1, 1) = "\") ? SubStr(this.InstallDir, 1, StrLen(this.InstallDir)-1) : this.InstallDir
            FileAppend(installPathStr, A_Appdata "\tomshi\installDir")
            if !this.hasAttempted {
                this.__addLogEditBox()
            }
            this.hasAttempted := true
            this.__changeInstallButton(true)
            if !DirExist(this.InstallDir) {
                this.__addLogEntry("creating install directory")
                DirCreate(this.InstallDir)
            }
            sleep 300
            this.__setProgress(10)
            if (installDirExist && (this.prevVer != false && VerCompare(this.prevVer, "v2.18.0") > 0)) || (this.isPatcher = true) {
                this.__installDump(true)
                this.__patchInstall()
                return
            }
            this.__installDump()
            this.__setProgress(30)
            this.__addLogEntry("unzipping release contents")
            if this.__unzip(this.WorkDir "\yes.value.zip", this.InstallDir) != true {
                this.__setProgress(100)
                this["Progress"].opt("CRed")
                this.__exit()
                throw(Error("Unable to Unzip install files", -1))
            }
            this.__setProgress(40)
            ;// move lib folder
            this.__addLogEntry("moving lib files")
            DirMove(this.InstallDir "\lib", A_AppData "\tomshi\lib", 2)
            dirMoved := false
            loop 10 {
                if !DirExist(A_AppData "\tomshi\lib") {
                    sleep 500
                    continue
                }
                dirMoved := true
                break
            }
            this.__setProgress(50)
            if !dirMoved {
                this.__exit()
                throw TargetError("Failed to move lib folder")
            }
            this.__baselineSettings()
            this.__setProgress(60)
            if !this.nodeInstalled() {
                if !this.__installNode(this.InstallDir "\nodejs.msi")
                    throw Error("Installing NodeJS failed. Please try the installation again.", -1)
            }
            this.__setProgress(70)
            this.__deleteInstallFiles()
            this.__runCoreFunc()
            this.__setProgress(80)
            this.__installPremRemote()
            this.__setProgress(85)

            ;// set current adobe versions in settings.ini
            this.__addLogEntry("setting current adobe versions in settings.ini")
            try RunWait(this.InstallDir "\Support Files\Release Assets\Install Packages\InstallPremOverride.ahk")
            sleep 1000
            this.__setProgress(90)
            ;// creating initialise shortcut
            startupScript := this.InstallDir "\PC Startup\Initialise.ahk"
            ; FileCreateShortcut(startupScript, A_AppData "\Microsoft\Windows\Start Menu\Programs\Startup\Initialise.ahk - Shortcut.lnk")
            this.__adjustVersion()

            ;//! finished
            this.__setProgress(100)
            this["Progress"].opt("CLime")
            try FileDelete(A_AppData "\tomshi\installing")
            this.Destroy()
        }

        /** This function cuts repeat code for dealing with some first time settings */
        __runSettingsInstall(filename, catchText, workingDir := "") {
            try RunWait(filename, workingDir)
            catch
                this.__addLogEntry(catchText)
        }

        __baselineSettings() {
            this.__addLogEntry("handling settings.ini file")
            this.__runSettingsInstall(this.InstallDir "\Support Files\Release Assets\Install Packages\baseLineSettings.ahk", "failed to generate updated settings.ini file")
        }

        __adjustVersion() {
            if FileExist(A_MyDocuments "\tomshi\settings.ini")
                IniWrite("yes.value", A_MyDocuments "\tomshi\settings.ini", "Track", "version")
        }

        __installPremRemote() {
            if !FileExist(this.InstallDir "\Support Files\Release Assets\Install Packages\installPremRemote.ahk") {
                this.__exit()
                this.__addLogEntry("Couldn't find installPremRemote.ahk")
                this.__addLogEntry("Failed to install PremiereRemote")
                throw TargetError("Couldn't find installPremRemote.ahk")
            }
            this.__addLogEntry("installing PremiereRemote")
            extensionsPath := A_AppData "\Adobe\CEP\extensions"
            if !DirExist(extensionsPath) {
                try DirCreate(extensionsPath)
                catch {
                    this.__addLogEntry("Failed to install PremiereRemote")
                    return
                }
            }
            try instRemote := RunWait(this.InstallDir "\Support Files\Release Assets\Install Packages\installPremRemote.ahk 1")
            catch {
                this.__addLogEntry("Failed to wait for installPremRemote.ahk")
                this.__addLogEntry("Failed to install PremiereRemote")
                return
            }
            switch instRemote {
                ;// const class
                ;// CONST.ErrorCode.GENERIC_PASS || CONST.ErrorCode.PREMIEREREMOTE_INSTALL_PASS || CONST.ErrorCode.PREMIEREREMOTE_UPDATE_PASS
                case 1, 59, 65:
                    this.__addLogEntry("Installing PremiereRemote complete")

                ;// CONST.ErrorCode.DOCKER_NOT_INSTALLED
                case 11: this.__addLogEntry("Docker is NOT installed. Installing PremiereRemote was aborted.")

                ;// CONST.ErrorCode.REPO_INSTALL_FAIL
                case 21: this.__addLogEntry("Tomshi Repo installation did not complete correctly. Please uninstall and try again.")

                ;// CONST.ErrorCode.NODEJS_INSTALL_FAIL
                case 31: this.__addLogEntry("NodeJS is NOT installed. Installing PremiereRemote was aborted.")

                ;// CONST.ErrorCode.PNPM_INSTALL_FAILED
                case 32: this.__addLogEntry("pnpm failed to install node_modules. Installing PremiereRemote was aborted.")

                ;// CONST.ErrorCode.ADOBE_NOT_INSTALLED
                case 52: this.__addLogEntry("Installing PremiereRemote FAILED. Adobe programs not found")

                ;// CONST.ErrorCode.PREMIEREREMOTE_CCX_NOT_FOUND
                case 56: this.__addLogEntry("PremiereRemote .ccx file could not be found. Installation aborted.")

                ;// CONST.ErrorCode.PREMIEREREMOTE_VER_LOWER
                case 57: this.__addLogEntry("Current PremiereRemote version already installed.")

                ;// CONST.ErrorCode.PREMIEREREMOTE_INSTALL_CANCEL
                case 58: this.__addLogEntry("Installing PremiereRemote FAILED. User Aborted Installation.")

                ;// CONST.ErrorCode.PREMIEREREMOTE_STAGING_NOT_FOUND
                case 62: this.__addLogEntry("Installing PremiereRemote FAILED. Plugin files not found with installation.")

                ;// CONST.ErrorCode.ADOBE_PROGRAM_OPEN
                case 63: this.__addLogEntry("Installing PremiereRemote FAILED. Adobe program was open. Close and try again.")

                ;// CONST.ErrorCode.PREMIEREREMOTE_ROBOCOPY_FAIL
                case 64: this.__addLogEntry("Installing PremiereRemote FAILED. Failed to copy AERemote files.")

                default: this.__addLogEntry("Installing PremiereRemote FAILED. Error code: " instRemote)
            }
            sleep 500
            return
        }

        __installNode(path) {
            this.__addLogEntry("installing nodejs")
            nodeExitCode := RunWait('*RunAs msiexec.exe /i "' . path . '" /qn /norestart',, "Hide")
            sleep 100
            if nodeExitCode != 0 {
                this.__addLogEntry("NodeJS installation FAILED.")
                return false
            }
            return true
        }

        __runCoreFunc() {
            this.__addLogEntry("running Core Functionality.ahk")
            ;// stops core func getting run as admin
            try Run(this.InstallDir "\Core Functionality.ahk")
            catch {
                this.__exit()
                throw TargetError("Failed to run Core Functionality.ahk")
            }
            sleep 1500
            try RunWait(this.InstallDir "\Support Files\Release Assets\Install Packages\waitCoreFunc.ahk")
        }

        __findAHK() {
            for _, path in [
                A_ProgramFiles "\AutoHotkey\v2\AutoHotkey64.exe",
                A_ProgramFiles "\AutoHotkey\AutoHotkey64.exe"
            ] {
                if FileExist(path) {
                    return path
                }
            }
            return false
        }

        dockerInstalled() {
            for p in [A_ProgramFiles "\Docker\Docker\resources\bin\docker.exe"
                    , A_ProgramFiles "\Docker\Docker\Docker Desktop.exe"]
                if FileExist(p)
                    return true
            for dir in StrSplit(EnvGet("PATH"), ";", " `t`"")
                if dir != "" && FileExist(dir "\docker.exe")
                    return true
            return false
        }

        nodeInstalled() => (RegRead("HKLM\SOFTWARE\Node.js", "Version", 0))
}