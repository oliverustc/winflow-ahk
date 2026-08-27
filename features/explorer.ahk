#Requires AutoHotkey v2.0
#Include %A_ScriptDir%\config\apps.ahk
#Include %A_ScriptDir%\features\app_switcher.ahk

IsExplorerOrDesktopActive(*) {
    activeClass := WinGetClass("A")
    return activeClass = "CabinetWClass"
        || activeClass = "Progman"
        || activeClass = "WorkerW"
}

GetActiveFolderPath() {
    activeHwnd := WinExist("A")
    activeClass := WinGetClass("ahk_id " activeHwnd)

    if activeClass = "Progman" || activeClass = "WorkerW"
        return A_Desktop

    if activeClass = "CabinetWClass" {
        for explorerWindow in ComObject("Shell.Application").Windows {
            try {
                if explorerWindow.HWND = activeHwnd
                    return explorerWindow.Document.Folder.Self.Path
            }
        }
    }

    throw Error("无法取得当前资源管理器目录。")
}

OpenTerminalHere() {
    global wt
    try {
        folderPath := GetActiveFolderPath()
        Run Format('"{1}" -d "{2}"', wt, folderPath)
    } catch as err {
        MsgBox err.Message, "打开终端失败", "Iconx"
    }
}

OpenVSCodeHere() {
    global vscode
    try {
        folderPath := GetActiveFolderPath()
        executablePath := ResolveLaunchExecutable(vscode)
        Run Format('"{1}" "{2}"', executablePath, folderPath)
    } catch as err {
        MsgBox err.Message, "打开 VS Code 失败", "Iconx"
    }
}
