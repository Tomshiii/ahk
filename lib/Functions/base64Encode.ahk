Base64Encode(pString, encoding := "UTF-8") {
    size := StrPut(pString, encoding)        ;// bytes, including the null terminator
    bin := Buffer(size, 0)
    StrPut(pString, bin, encoding)
    length := size - StrPut("", encoding)    ;// exclude the null terminator

    DllCall("crypt32.dll\CryptBinaryToStringA"
        , "ptr", bin, "uint", length, "uint", 0x40000001, "ptr", 0, "uint*", &base64Length := 0)

    base64 := Buffer(base64Length, 0)
    DllCall("crypt32.dll\CryptBinaryToStringA"
        , "ptr", bin, "uint", length, "uint", 0x40000001, "ptr", base64, "uint*", &base64Length)

    return StrGet(base64, "UTF-8")
}