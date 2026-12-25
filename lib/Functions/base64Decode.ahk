Base64Decode(pString, encoding := "UTF-8") {
    DllCall("crypt32.dll\CryptStringToBinaryA"
        , "astr", pString, "uint", 0, "uint", 0x1
        , "ptr", 0, "uint*", &outLength := 0, "ptr", 0, "ptr", 0)
    bin := Buffer(outLength + 2, 0)    ;// room for a UTF-16 null terminator
    DllCall("crypt32.dll\CryptStringToBinaryA"
        , "astr", pString, "uint", 0, "uint", 0x1
        , "ptr", bin, "uint*", &outLength, "ptr", 0, "ptr", 0)

    return StrGet(bin, encoding)
}