; { \\ #Includes
#Include '%A_Appdata%\tomshi\lib'
#Include Classes\ptf.ahk
; }

SplitPath(A_LineFile,, &currentDir)

;// delete existing exe
loop files currentDir "\*.*", "F" {
  if A_LoopFileName ~= 'i)^mult-dl_\d+(?:\.\d+)*(?:-[a-z]\d+)?-installer\.exe$' {
    try FileDelete(A_LoopFileFullPath)
    catch {
      throw MethodError("Deleting old exe failed. File may be open.")
    }
  }
}

currentScript := FileRead(currentDir "\mult-dl.ahk")
currVer := false
loop parse currentScript, "`n", "`r" {
  if InStr(A_LoopField, 'global currentVer :=') {
    currVer := RegExMatch(A_LoopField, 'i)"\K\d+(?:\.\d+)*(?:-[a-z]\d+)?(?=")', &m) ? m[0] : ""
    break
  }
}
if !currVer
  throw UnsetError("Couldn't determine current version")

RunWait '"' ptf.ProgFi '\AutoHotkey\Compiler\Ahk2Exe.exe"'
  . ' /in "' ptf.rootDir '\Streamdeck AHK\download\mult-dl.ahk"'
  . ' /out "' ptf.rootDir '\Streamdeck AHK\download\mult-dl_' currVer '-installer.exe"'
  . ' /icon "' ptf.rootDir '\Support Files\Icons\multDL.ico"'
  . ' /base "' ptf.ProgFi '\AutoHotkey\v2\AutoHotkey64.exe"'
  . ' /compress 0'