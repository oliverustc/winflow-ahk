#Requires AutoHotkey v2.0
#Include %A_ScriptDir%\config\apps.ahk
#Include %A_ScriptDir%\features\app_switcher.ahk
#Include %A_ScriptDir%\lib\application_launch.ahk

IsExplorerOrDesktopActive(*) {
    try activeClass := WinGetClass("A")
    catch
        return false
    return activeClass = "CabinetWClass"
        || activeClass = "Progman"
        || activeClass = "WorkerW"
}

GetExplorerTabHwnd(explorerWindow) {
    try {
        shellBrowser := ComObjQuery(
            explorerWindow,
            "{4C96BE40-915C-11CF-99D3-00AA004AE837}", ; SID_STopLevelBrowser
            "{000214E2-0000-0000-C000-000000000046}"  ; IID_IShellBrowser
        )
        tabHwnd := 0
        ComCall(3, shellBrowser, "Ptr*", &tabHwnd) ; IOleWindow::GetWindow
        return tabHwnd
    }
    return 0
}

GetActiveFolderPath() {
    activeHwnd := WinExist("A")
    if !activeHwnd
        throw Error("无法取得当前资源管理器目录。")
    activeClass := WinGetClass("ahk_id " activeHwnd)

    if activeClass = "Progman" || activeClass = "WorkerW"
        return A_Desktop

    if activeClass = "CabinetWClass" {
        ; Windows 11 资源管理器多标签页共享顶层 HWND，需匹配当前活动的 ShellTabWindowClass。
        activeTabHwnd := 0
        try activeTabHwnd := ControlGetHwnd("ShellTabWindowClass1", "ahk_id " activeHwnd)

        candidatePaths := []
        seenCandidates := Map()
        for explorerWindow in ComObject("Shell.Application").Windows {
            try {
                if explorerWindow.HWND != activeHwnd
                    continue
                folderPath := explorerWindow.Document.Folder.Self.Path
                if activeTabHwnd {
                    if GetExplorerTabHwnd(explorerWindow) = activeTabHwnd {
                        if folderPath = "" || !DirExist(folderPath)
                            throw Error("当前标签页不是有效的文件系统目录。")
                        return folderPath
                    }
                    if folderPath != "" {
                        key := StrLower(folderPath)
                        if !seenCandidates.Has(key) {
                            seenCandidates[key] := true
                            candidatePaths.Push(folderPath)
                        }
                    }
                } else {
                    if folderPath = "" || !DirExist(folderPath)
                        throw Error("当前窗口不是有效的文件系统目录。")
                    return folderPath
                }
            } catch as err {
                if err.Message = "当前标签页不是有效的文件系统目录。"
                    || err.Message = "当前窗口不是有效的文件系统目录。"
                    throw err
            }
        }
        if candidatePaths.Length = 1 {
            if !DirExist(candidatePaths[1])
                throw Error("当前窗口不是有效的文件系统目录。")
            return candidatePaths[1]
        }
        if candidatePaths.Length > 1
            throw Error("无法识别当前资源管理器活动标签页。")
    }

    throw Error("无法取得当前资源管理器目录。")
}

; Windows 命令行解析会把闭合双引号前的反斜杠视为转义符（例如 "C:\" 会被解析为 C:"），
; 需将末尾连续反斜杠翻倍并转义内部双引号。
QuoteWindowsCommandArg(arg) {
    escaped := RegExReplace(arg, '(\\*)"', '$1$1\"')
    escaped := RegExReplace(escaped, '(\\+)$', '$1$1')
    return '"' escaped '"'
}

OpenTerminalHere() {
    global wt
    try {
        folderPath := GetActiveFolderPath()
    } catch as err {
        MsgBox err.Message, "打开终端失败", "Iconx"
        return
    }
    if Trim(wt) = "" {
        RunApplication("", "Windows Terminal", "terminal")
        return
    }
    RunApplication(
        Format('"{1}" -d {2}', wt, QuoteWindowsCommandArg(folderPath)),
        "Windows Terminal",
        "terminal"
    )
}

OpenVSCodeHere() {
    global vscode
    try {
        folderPath := GetActiveFolderPath()
    } catch as err {
        MsgBox err.Message, "打开 VS Code 失败", "Iconx"
        return
    }
    executablePath := ResolveLaunchExecutable(vscode)
    if Trim(executablePath) = "" {
        RunApplication("", "Visual Studio Code", "vscode")
        return
    }
    RunApplication(
        Format('"{1}" {2}', executablePath, QuoteWindowsCommandArg(folderPath)),
        "Visual Studio Code",
        "vscode"
    )
}
