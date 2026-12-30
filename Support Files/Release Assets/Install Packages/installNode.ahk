#Include downloadNode.ahk

path := A_WorkingDir "\nodejs.msi"
downloadNode(path)
exitCode := RunWait('msiexec.exe /i "' . path . '" /qn /norestart',, "Hide")
sleep 100
;// only delete the installer once it has actually installed, otherwise it can be retried
if exitCode != 0 {
    ;// CONST.NODEJS_INSTALL_FAIL
    ExitApp(31)
}
FileDelete(path)
ExitApp()