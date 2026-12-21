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

DecodeJsonString(raw) {
    result := ""
    idx := 1
    len := StrLen(raw)
    while idx <= len {
        ch := SubStr(raw, idx, 1)
        if ch != "\" || idx = len {
            result .= ch
            idx += 1
            continue
        }
        next := SubStr(raw, idx + 1, 1)
        if next = "\" || next = '"' || next = "/" {
            result .= next
            idx += 2
        } else if next = "n" {
            result .= "`n"
            idx += 2
        } else if next = "r" {
            result .= "`r"
            idx += 2
        } else if next = "t" {
            result .= "`t"
            idx += 2
        } else if next = "b" {
            result .= Chr(8)
            idx += 2
        } else if next = "f" {
            result .= Chr(12)
            idx += 2
        } else if next = "u" && idx + 5 <= len {
            hex := SubStr(raw, idx + 2, 4)
            if RegExMatch(hex, "^[0-9A-Fa-f]{4}$") {
                result .= Chr(Integer("0x" hex))
                idx += 6
            } else {
                result .= next
                idx += 2
            }
        } else {
            result .= next
            idx += 2
        }
    }
    return result
}

; 当前焦点位于 Arke 窗口时，从其 settings.json 的 session 中读取当前活动标签/窗格的目录。
GetArkeActiveFolderPath() {
    try {
        activeHwnd := WinExist("A")
        if !activeHwnd || WinGetClass("ahk_id " activeHwnd) != "ArkeWindow"
            return ""
    } catch {
        return ""
    }

    settingsPath := EnvGet("APPDATA") "\Arke\settings.json"
    if !FileExist(settingsPath)
        return ""

    try content := FileRead(settingsPath, "UTF-8")
    catch
        return ""

    if !RegExMatch(
        content,
        's)"session"\s*:\s*\{\s*"tabs"\s*:\s*\[(.*?)\]\s*,\s*"active"\s*:\s*(\d+)',
        &sessionMatch
    )
        return ""

    tabsBlock := sessionMatch[1]
    activeTabIndex := Integer(sessionMatch[2]) + 1

    tabs := []
    pos := 1
    while RegExMatch(
        tabsBlock,
        's)\{\s*"panes"\s*:\s*\[(.*?)\]\s*,\s*"active_pane"\s*:\s*(\d+)',
        &tabMatch,
        pos
    ) {
        tabs.Push({PanesBlock: tabMatch[1], ActivePaneIndex: Integer(tabMatch[2]) + 1})
        pos := tabMatch.Pos + tabMatch.Len
    }
    if activeTabIndex < 1 || activeTabIndex > tabs.Length
        return ""

    activeTab := tabs[activeTabIndex]
    panes := []
    pos := 1
    while RegExMatch(activeTab.PanesBlock, '"((?:[^"\\]|\\.)*)"', &paneMatch, pos) {
        panes.Push(DecodeJsonString(paneMatch[1]))
        pos := paneMatch.Pos + paneMatch.Len
    }
    if activeTab.ActivePaneIndex < 1 || activeTab.ActivePaneIndex > panes.Length
        return ""

    folderPath := panes[activeTab.ActivePaneIndex]
    return (folderPath != "" && DirExist(folderPath)) ? folderPath : ""
}

OpenNewTerminal() {
    global wt
    folderPath := GetArkeActiveFolderPath()
    if folderPath != "" {
        executablePath := ResolveLaunchExecutable(wt)
        if Trim(executablePath) != "" {
            RunApplication(
                Format('"{1}" -d {2}', executablePath, QuoteWindowsCommandArg(folderPath)),
                "Windows Terminal",
                "terminal"
            )
            return
        }
    }
    RunApplication(wt, "Windows Terminal", "terminal")
}

OpenNewWezTerm() {
    global wezterm
    folderPath := GetArkeActiveFolderPath()
    if folderPath != "" {
        executablePath := ResolveLaunchExecutable(wezterm)
        if Trim(executablePath) != "" {
            RunApplication(
                Format('"{1}" start --cwd {2}', executablePath, QuoteWindowsCommandArg(folderPath)),
                "WezTerm",
                "wezterm"
            )
            return
        }
    }
    RunApplication(wezterm, "WezTerm", "wezterm")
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
