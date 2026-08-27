#Requires AutoHotkey v2.0

GetWindowDesktopInfo(hwnd) {
    winTitle := "ahk_id " hwnd

    try {
        if VD.IsWindowPinned(winTitle)
            return {Num: 0, Label: "全部"}
    }

    try {
        desktopNum := VD.getDesktopNumOfWindow(winTitle)
        if desktopNum > 0
            return {Num: desktopNum, Label: "VD " desktopNum}
    }

    return {Num: -1, Label: "?"}
}
