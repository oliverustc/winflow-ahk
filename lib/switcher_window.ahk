#Requires AutoHotkey v2.0
#Include %A_ScriptDir%\lib\window_desktop.ahk

IsBasicSwitcherWindowEligible(hwnd) {
    if !hwnd || hwnd = A_ScriptHwnd
        return false

    winTitle := "ahk_id " hwnd
    try {
        if !DllCall("user32\IsWindowVisible", "Ptr", hwnd, "Int")
            return false
        if Trim(WinGetTitle(winTitle)) = ""
            return false

        style := WinGetStyle(winTitle)
        exStyle := WinGetExStyle(winTitle)
        if !(style & 0x10000000) ; WS_VISIBLE
            return false
        if exStyle & 0x80 ; WS_EX_TOOLWINDOW
            return false
    } catch {
        return false
    }

    return true
}

CreateSwitcherWindowRecord(hwnd, preloaded := 0) {
    winTitle := "ahk_id " hwnd
    if IsObject(preloaded) {
        title := preloaded.Title
        processPath := preloaded.ProcessPath
        processName := preloaded.ProcessName
    } else {
        pid := WinGetPID(winTitle)
        processPath := ProcessGetPath(pid)
        processName := WinGetProcessName(winTitle)
        title := Trim(WinGetTitle(winTitle))
    }
    desktop := GetWindowDesktopInfo(hwnd)
    isMinimized := WinGetMinMax(winTitle) = -1

    return {
        Hwnd: hwnd,
        Title: title,
        ProcessPath: processPath,
        ProcessName: processName,
        DesktopNum: desktop.Num,
        DesktopLabel: desktop.Label,
        IsMinimized: isMinimized,
        State: isMinimized ? "已最小化" : "运行中"
    }
}
