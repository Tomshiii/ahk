;// this code simply adds all the game names to a group

SplitPath(A_LineFile,, &currDir)
;// games.txt can be missing on a fresh install, FileRead would throw and take the whole script down with it
if FileExist(currDir "\games.txt") {
    list := FileRead(currDir "\games.txt")
    splitList := StrSplit(list, [","], "`n`r")

    for v in splitList {
        GroupAdd("games", v)
    }
}