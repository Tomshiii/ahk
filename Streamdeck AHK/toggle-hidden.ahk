; { \\ #Includes
#Include '%A_Appdata%\tomshi\lib'
#Include Classes\cmd.ahk
; }

;// this script toggles the `Hide protected operating system files` option and refreshes any open `Explorer` windows.
;// calls an accompanying `.ps1` file

SplitPath(A_LineFile,, &currentDir)

command := 'powershell -ExecutionPolicy Bypass -File toggle-hidden.ps1'
cmd.run(,,, Format('powershell -c ' command), currentDir, "Hide")
ExitApp()