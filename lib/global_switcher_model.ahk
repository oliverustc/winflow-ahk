#Requires AutoHotkey v2.0
#Include %A_ScriptDir%\lib\switcher_window.ahk

GlobalSwitcherNormalizePath(path) {
    return StrLower(path)
}

GlobalSwitcherIsWindowEligible(hwnd, currentDesktop := 0) {
    if !IsBasicSwitcherWindowEligible(hwnd)
        return false

    winTitle := "ahk_id " hwnd
    try {
        windowClass := WinGetClass(winTitle)
        if windowClass = "Progman" || windowClass = "WorkerW"
            || windowClass = "Shell_TrayWnd"
            return false

        ; Windows 10/11 会为部分后台应用保留一个被 DWM 隐藏的窗口，
        ; 但位于其他虚拟桌面的正常窗口也会被标记为 DWM_CLOAKED_SHELL (0x2)。
        cloaked := 0
        if DllCall(
            "dwmapi\DwmGetWindowAttribute",
            "Ptr", hwnd,
            "Int", 14, ; DWMWA_CLOAKED
            "UInt*", &cloaked,
            "Int", 4,
            "Int"
        ) = 0 && cloaked {
            if cloaked != 2
                return false
            if currentDesktop <= 0
                try currentDesktop := VD.getCurrentDesktopNum()
            desktopNum := 0
            try desktopNum := VD.getDesktopNumOfWindow(winTitle)
            if desktopNum <= 0 || (currentDesktop > 0 && desktopNum = currentDesktop)
                return false
        }

        processName := StrLower(WinGetProcessName(winTitle))
        if processName = "shellexperiencehost.exe"
            || processName = "searchhost.exe"
            || processName = "startmenuexperiencehost.exe"
            || processName = "textinputhost.exe"
            return false
    } catch {
        return false
    }

    return true
}

GetGlobalSwitcherApps() {
    apps := []
    indexes := Map()
    currentDesktop := 0
    try currentDesktop := VD.getCurrentDesktopNum()

    ; WinGetList 的结果按系统 Z 序排列，正好可作为 MRU 的近似顺序。
    for hwnd in WinGetList() {
        if !GlobalSwitcherIsWindowEligible(hwnd, currentDesktop)
            continue

        winTitle := "ahk_id " hwnd
        try {
            pid := WinGetPID(winTitle)
            processPath := ProcessGetPath(pid)
            processName := WinGetProcessName(winTitle)
            key := GlobalSwitcherNormalizePath(processPath)
            if key = ""
                key := StrLower(processName) ":" pid
            ; 传统 UWP 窗口都由 ApplicationFrameHost 承载，不能按宿主路径合并。
            if StrLower(processName) = "applicationframehost.exe"
                key .= ":" StrLower(Trim(WinGetTitle(winTitle)))

            window := CreateSwitcherWindowRecord(hwnd)

            if indexes.Has(key) {
                apps[indexes[key]].Windows.Push(window)
                continue
            }

            app := {
                Key: key,
                Name: GlobalSwitcherGetAppName(processName),
                ProcessPath: processPath,
                ProcessName: processName,
                Windows: [window]
            }
            apps.Push(app)
            indexes[key] := apps.Length
        }
    }

    return apps
}

GlobalSwitcherGetAppName(processName) {
    return RegExReplace(processName, "i)\.exe$")
}

