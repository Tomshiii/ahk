; { \\ #Includes
#Include '%A_Appdata%\tomshi\lib'
#Include Classes\Apps\VSCode.ahk
#Include Classes\ptf.ahk
; }

SplitPath(A_LineFile,, &dir)
SetWorkingDir(dir)

if !VSCode.__isInstalled() || !DirExist(ptf.UserProfile "\.vscode")
    throw TargetError("vscode is not installed", -1)

if !thqbyExt := cmd.result('code --list-extensions --show-versions | findstr /i "thqby.vscode-autohotkey2-lsp"')
    throw TargetError("thqby extension is not installed")

thqbyExt := StrReplace(thqbyExt, "@", "-",,, 1)
DirCreate(ptf.UserProfile "\.vscode\extensions\")
DirCopy(dir "\local.ahk2-null-highlight-1.0.1", ptf.UserProfile "\.vscode\extensions\local.ahk2-null-highlight-1.0.1", true)
FileCopy(dir "\ahk2.tmLanguage.json", ptf.UserProfile "\.vscode\extensions\" thqbyExt "\syntaxes\ahk2.tmLanguage.json", true)