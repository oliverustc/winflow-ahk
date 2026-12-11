#Requires AutoHotkey v2.0
#Include %A_ScriptDir%\lib\global_switcher_model.ahk

GetVirtualDesktopDisplayName(desktopNum) {
    name := ""
    try name := Trim(VD.getNameFromDesktopNum(desktopNum))
    return name != "" ? name : "桌面 " desktopNum
}

GetVirtualDesktopWallpaperPath(desktopNum) {
    path := ""
    try path := Trim(VD.getWallpaperFromDesktopNum(desktopNum))
    if path != "" && FileExist(path)
        return path
    try {
        fallback := Trim(RegRead("HKEY_CURRENT_USER\Control Panel\Desktop", "WallPaper", ""))
        if fallback != "" && FileExist(fallback)
            return fallback
    }
    return ""
}

; 从 Windows 注册表读取虚拟桌面稳定 GUID 列表（每 16 字节对应 32 位十六进制字符串）。
GetVirtualDesktopIds() {
    ids := []
    try {
        rawHex := RegRead(
            "HKEY_CURRENT_USER\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VirtualDesktops",
            "VirtualDesktopIDs",
            ""
        )
        if Type(rawHex) = "String" {
            rawHex := StrUpper(Trim(rawHex))
            count := Floor(StrLen(rawHex) / 32)
            Loop count
                ids.Push(SubStr(rawHex, (A_Index - 1) * 32 + 1, 32))
        }
    }
    return ids
}

GetVirtualDesktopMonitors() {
    monitors := []
    count := Max(1, MonitorGetCount())
    primary := MonitorGetPrimary()
    Loop count {
        MonitorGet A_Index, &left, &top, &right, &bottom
        monitors.Push({
            Index: A_Index,
            Left: left,
            Top: top,
            Right: right,
            Bottom: bottom,
            Width: Max(1, right - left),
            Height: Max(1, bottom - top),
            IsPrimary: (A_Index = primary)
        })
    }

    ; 按物理屏幕从左到右排序，保证多显示器缩略图与桌面真实左右排列一致。
    n := monitors.Length
    Loop n - 1 {
        i := A_Index
        Loop n - i {
            j := A_Index
            a := monitors[j]
            b := monitors[j + 1]
            if a.Left > b.Left || (a.Left = b.Left && a.Top > b.Top) {
                monitors[j] := b
                monitors[j + 1] := a
            }
        }
    }
    return monitors
}

FindMonitorOrderForRect(monitors, x, y, w, h) {
    if monitors.Length <= 1
        return 1
    cx := x + w / 2.0
    cy := y + h / 2.0
    bestIdx := 1
    bestArea := -1
    bestDist := 1.0e18

    for idx, mon in monitors {
        if cx >= mon.Left && cx <= mon.Right && cy >= mon.Top && cy <= mon.Bottom
            return idx

        overlapW := Max(0, Min(x + w, mon.Right) - Max(x, mon.Left))
        overlapH := Max(0, Min(y + h, mon.Bottom) - Max(y, mon.Top))
        area := overlapW * overlapH
        if area > bestArea {
            bestArea := area
            bestIdx := idx
        }

        mcx := (mon.Left + mon.Right) / 2.0
        mcy := (mon.Top + mon.Bottom) / 2.0
        dist := (cx - mcx) * (cx - mcx) + (cy - mcy) * (cy - mcy)
        if bestArea <= 0 && dist < bestDist {
            bestDist := dist
            bestIdx := idx
        }
    }
    return bestIdx
}

GetVirtualDesktopSnapshot(originHwnd := 0) {
    desktopCount := 1
    try desktopCount := Max(1, VD.getCount())

    currentDesktop := 1
    try currentDesktop := VD.getCurrentDesktopNum()
    if currentDesktop < 1 || currentDesktop > desktopCount
        currentDesktop := 1

    monitors := GetVirtualDesktopMonitors()
    desktopIds := GetVirtualDesktopIds()

    desktops := []
    desktopAppIndexes := []
    Loop desktopCount {
        desktops.Push({
            Num: A_Index,
            Id: (A_Index <= desktopIds.Length ? desktopIds[A_Index] : ""),
            Name: GetVirtualDesktopDisplayName(A_Index),
            WallpaperPath: GetVirtualDesktopWallpaperPath(A_Index),
            IsCurrent: (A_Index = currentDesktop),
            Windows: [],
            Apps: [],
            WindowCount: 0
        })
        desktopAppIndexes.Push(Map())
    }

    pinnedWindows := []
    pidCache := Map()

    ; Windows 11 中非当前虚拟桌面的窗口被 DWM 隐匿（DWMWA_CLOAKED = 2），
    ; 必须开启 DetectHiddenWindows 才能通过 WinGetList 完整枚举所有虚拟桌面的窗口。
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
                appKey := GlobalSwitcherNormalizePath(processPath)
                if appKey = ""
                    appKey := StrLower(processName) ":" pid
                if StrLower(processName) = "applicationframehost.exe"
                    appKey .= ":" StrLower(title)

                window := CreateSwitcherWindowRecord(hwnd, {
                    Title: title,
                    ProcessPath: processPath,
                    ProcessName: processName
                })
                window.AppKey := appKey
                window.AppName := GlobalSwitcherGetAppName(processName)

                wx := 0, wy := 0, ww := 0, wh := 0
                try WinGetPos(&wx, &wy, &ww, &wh, winTitle)
                window.Bounds := {X: wx, Y: wy, Width: Max(1, ww), Height: Max(1, wh)}
                window.MonitorOrder := FindMonitorOrderForRect(monitors, wx, wy, ww, wh)

                if window.DesktopNum = 0 {
                    pinnedWindows.Push(window)
                    continue
                }

                if window.DesktopNum < 1 || window.DesktopNum > desktopCount
                    continue

                desktop := desktops[window.DesktopNum]
                desktop.Windows.Push(window)
                desktop.WindowCount := desktop.Windows.Length

                appIndexMap := desktopAppIndexes[window.DesktopNum]
                if appIndexMap.Has(appKey) {
                    app := desktop.Apps[appIndexMap[appKey]]
                    app.Windows.Push(window)
                    app.WindowCount := app.Windows.Length
                } else {
                    desktop.Apps.Push({
                        Key: appKey,
                        Name: window.AppName,
                        ProcessPath: processPath,
                        ProcessName: processName,
                        SampleHwnd: hwnd,
                        Windows: [window],
                        WindowCount: 1
                    })
                    appIndexMap[appKey] := desktop.Apps.Length
                }
            }
        }
    } finally {
        DetectHiddenWindows(prevDetectHidden)
    }

    originTitle := ""
    originDesktopNum := -1
    originPinned := false
    if originHwnd && WinExist("ahk_id " originHwnd) {
        try originTitle := Trim(WinGetTitle("ahk_id " originHwnd))
        originInfo := GetWindowDesktopInfo(originHwnd)
        originDesktopNum := originInfo.Num
        originPinned := (originInfo.Num = 0)
    }

    return {
        Count: desktopCount,
        CurrentNum: currentDesktop,
        Monitors: monitors,
        Desktops: desktops,
        PinnedWindows: pinnedWindows,
        OriginHwnd: originHwnd,
        OriginTitle: originTitle,
        OriginDesktopNum: originDesktopNum,
        OriginPinned: originPinned
    }
}
