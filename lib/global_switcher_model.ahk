#Requires AutoHotkey v2.0
#Include %A_ScriptDir%\lib\switcher_window.ahk

GlobalSwitcherNormalizePath(path) {
    return StrLower(path)
}

GlobalSwitcherIsExcludedProcess(processName) {
    static excluded := Map(
        "shellexperiencehost.exe", true,
        "searchhost.exe", true,
        "startmenuexperiencehost.exe", true,
        "textinputhost.exe", true
    )
    return excluded.Has(StrLower(processName))
}

GlobalSwitcherIsWindowEligible(hwnd, currentDesktop := 0, processName := "") {
    if !IsBasicSwitcherWindowEligible(hwnd)
        return false

    winTitle := "ahk_id " hwnd
    try {
        windowClass := WinGetClass(winTitle)
        if windowClass = "Progman" || windowClass = "WorkerW"
            || windowClass = "Shell_TrayWnd"
            return false

        if !IsSwitcherWindowCloakedEligible(hwnd, currentDesktop)
            return false

        if processName = ""
            processName := WinGetProcessName(winTitle)
        if GlobalSwitcherIsExcludedProcess(processName)
            return false
    } catch {
        return false
    }

    return true
}

GetGlobalSwitcherApps() {
    apps := []
    indexes := Map()
    pidCache := Map()
    currentDesktop := 0
    try currentDesktop := VD.getCurrentDesktopNum()

    ; Windows 10/11 上其他虚拟桌面的窗口在默认枚举中会被视为隐藏窗口，
    ; 需临时开启 DetectHiddenWindows 再配合可见性与 DWM cloaked 规则过滤。
    ; WinGetList 的结果按系统 Z 序排列，正好可作为 MRU 的近似顺序。
    prevDetectHidden := DetectHiddenWindows(true)
    try {
        for hwnd in WinGetList() {
            if !IsBasicSwitcherWindowEligible(hwnd)
                continue

            winTitle := "ahk_id " hwnd
            try {
                pid := WinGetPID(winTitle)
                if pidCache.Has(pid) {
                    proc := pidCache[pid]
                } else {
                    proc := {
                        Name: WinGetProcessName(winTitle),
                        Path: ProcessGetPath(pid)
                    }
                    pidCache[pid] := proc
                }

                if !GlobalSwitcherIsWindowEligible(hwnd, currentDesktop, proc.Name)
                    continue

                processPath := proc.Path
                processName := proc.Name
                title := Trim(WinGetTitle(winTitle))
                key := GlobalSwitcherNormalizePath(processPath)
                if key = ""
                    key := StrLower(processName) ":" pid
                ; 传统 UWP 窗口都由 ApplicationFrameHost 承载，不能按宿主路径合并。
                if StrLower(processName) = "applicationframehost.exe"
                    key .= ":" StrLower(title)

                window := CreateSwitcherWindowRecord(hwnd, {
                    Title: title,
                    ProcessPath: processPath,
                    ProcessName: processName
                })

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
    } finally {
        DetectHiddenWindows(prevDetectHidden)
    }

    return apps
}

GlobalSwitcherGetAppName(processName) {
    return RegExReplace(processName, "i)\.exe$")
}

