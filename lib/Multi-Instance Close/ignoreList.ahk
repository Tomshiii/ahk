; { \\ #Includes
#Include '%A_Appdata%\tomshi\lib'
#Include Classes\ptf.ahk
#Include Classes\Mip.ahk
; }

ignorelist := Mip("checklist.ahk", 1, "launcher.ahk", 1, "UIA.ahk", 1, "keypress-osd.exe", 1)

;// manually add any
ignorelist.Set(ptf.StreamDeckAHK "\Move project.ahk", 1)

;// loop add some dirs
loop files ptf.StreamDeckAHK "\download\*.ahk", "F"
    ignorelist.Set(A_LoopFileName, 1)
loop files ptf.StreamDeckAHK "\convert2\*.ahk", "F"
    ignorelist.Set(A_LoopFileName, 1)
loop files ptf.StreamDeckAHK "\trim\*.ahk", "F"
    ignorelist.Set(A_LoopFileName, 1)
loop files ptf.StreamDeckAHK "\update\*.ahk", "F"
    ignorelist.Set(A_LoopFileName, 1)