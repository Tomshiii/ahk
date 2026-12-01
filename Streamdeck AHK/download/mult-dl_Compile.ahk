; { \\ #Includes
#Include '%A_Appdata%\tomshi\lib'
#Include Classes\ptf.ahk
; }

RunWait '"' ptf.ProgFi '\AutoHotkey\Compiler\Ahk2Exe.exe"'
  . ' /in ' ptf.rootDir '"\Streamdeck AHK\download\mult-dl.ahk"'
  . ' /icon ' ptf.rootDir '"\Support Files\Icons\multDL.ico"'
  . ' /base "' ptf.ProgFi '\AutoHotkey\v2\AutoHotkey64.exe"'
  . ' /compress 0'

