#Requires AutoHotkey v2.0
#Include %A_ScriptDir%\lib\diagnostics.ahk

; 激活选择器中的窗口记录。窗口记录只需提供 Hwnd 和 DesktopNum。
ActivateWindowRecord(window) {
    winTitle := "ahk_id " window.Hwnd
    if !WinExist(winTitle)
        return false

    try {
        if window.DesktopNum > 0
            && window.DesktopNum != VD.getCurrentDesktopNum()
            VD.goToDesktopNum(window.DesktopNum, false)
    } catch as err {
        WriteDiagnosticLog(
            "window_desktop_activation",
            "hwnd=" window.Hwnd " desktop=" window.DesktopNum " | " Type(err) ": " err.Message
        )
    }

    try {
        if WinGetMinMax(winTitle) = -1
            WinRestore winTitle
        WinActivate winTitle
        return true
    } catch as err {
        WriteDiagnosticLog(
            "window_activation",
            "hwnd=" window.Hwnd " | " Type(err) ": " err.Message
        )
    }

    return false
}
