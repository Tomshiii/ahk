; { \\ #Includes
#Include '%A_Appdata%\tomshi\lib'
#Include Classes\cmd.ahk
; }

SplitPath(A_LineFile,, &currentDir)

files := ["after_effects_en_US.dat", "after_effects_en_US.source.dat", "en_missing_keys.txt", "en_review.csv", "en_review_comments.csv", "en_translator_comments.csv", "scan_cache.pkl"]
for f in files {
    if FileExist(currentDir "\" f)
        FileDelete(currentDir "\" f)
}

cmd.run(,,, "py buildDict.py", currentDir, "Hide")
for f in files {
    if f = "after_effects_en_US.dat"
        continue
    if FileExist(currentDir "\" f)
        FileDelete(currentDir "\" f)
}