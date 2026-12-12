#Requires AutoHotkey v2.0
#Include %A_ScriptDir%\lib\application_launch.ahk

; 将文本编码为可安全放入 URL 查询参数的 UTF-8 百分号格式。
UrlEncode(text) {
    bufferSize := StrPut(text, "UTF-8")
    utf8 := Buffer(bufferSize)
    StrPut(text, utf8, "UTF-8")
    encoded := ""

    Loop bufferSize - 1 {
        byte := NumGet(utf8, A_Index - 1, "UChar")
        isUnreserved := (byte >= 0x30 && byte <= 0x39)
            || (byte >= 0x41 && byte <= 0x5A)
            || (byte >= 0x61 && byte <= 0x7A)
            || byte = 0x2D
            || byte = 0x2E
            || byte = 0x5F
            || byte = 0x7E

        encoded .= isUnreserved ? Chr(byte) : Format("%{:02X}", byte)
    }

    return encoded
}

; 复制当前选区，并在读取完成后恢复包括图片和富文本在内的完整剪贴板。
GetSelectedText(timeoutSeconds := 0.3) {
    savedClipboard := ClipboardAll()

    try {
        ; 等待触发热键的 Alt 释放，避免与 ^c 叠加触发目标应用的快捷键或菜单栏。
        KeyWait "LAlt", "T0.25"
        KeyWait "RAlt", "T0.25"
        A_Clipboard := ""
        Send "^c"
        if !ClipWait(timeoutSeconds)
            return ""
        return Trim(A_Clipboard)
    } finally {
        A_Clipboard := savedClipboard
    }
}

OpenSelectedTextSearch(homeUrl, searchUrl, launchTarget := "") {
    selectedText := GetSelectedText()
    targetUrl := selectedText = ""
        ? homeUrl
        : searchUrl UrlEncode(selectedText)

    if launchTarget = ""
        RunApplication(targetUrl, "默认浏览器")
    else
        RunApplication(Format('"{1}" "{2}"', launchTarget, targetUrl), "搜索浏览器")
}

; 避免在终端、远程桌面和密码管理器中触发复制选区。
IsSelectedTextSearchAllowed(*) {
    try {
        activeClass := WinGetClass("A")
        if activeClass = "CASCADIA_HOSTING_WINDOW_CLASS"
            || activeClass = "ConsoleWindowClass"
            || activeClass = "TscShellContainerClass"
            return false

        processName := StrLower(WinGetProcessName("A"))
        static sensitiveProcesses := Map(
            "1password.exe", true,
            "bitwarden.exe", true,
            "keepass.exe", true,
            "keepassxc.exe", true,
            "mstsc.exe", true,
            "windowscredentialui.exe", true
        )
        return !sensitiveProcesses.Has(processName)
    }

    return false
}

