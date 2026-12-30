; { \\ #Includes
#Include '%A_Appdata%\tomshi\lib'
#Include Classes\ptf.ahk
; }

RunWait '"' ptf.ProgFi '\AutoHotkey\Compiler\Ahk2Exe.exe"'
  . ' /in "' ptf.rootDir '\releases\release\{1}.ahk"'
  . ' /out "' ptf.rootDir '\releases\release\{1}.exe"'
  . ' /base "' ptf.ProgFi '\AutoHotkey\v2\AutoHotkey64.exe"'
  . ' /compress 0'
