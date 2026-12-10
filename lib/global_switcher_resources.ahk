#Requires AutoHotkey v2.0
#Include %A_ScriptDir%\lib\global_switcher_model.ahk

global GLOBAL_SWITCHER_ICON_CACHE := Map()

GlobalSwitcherExtractWindowIcon(hwnd) {
    if !hwnd
        return 0
    iconHandle := 0
    for iconType in [1, 2, 0] { ; ICON_BIG, ICON_SMALL2, ICON_SMALL
        result := 0
        if DllCall(
            "user32\SendMessageTimeoutW",
            "Ptr", hwnd,
            "UInt", 0x007F, ; WM_GETICON
            "UPtr", iconType,
            "Ptr", 0,
            "UInt", 0x0002, ; SMTO_ABORTIFHUNG
            "UInt", 80,
            "UPtr*", &result,
            "Ptr"
        ) && result {
            iconHandle := result
            break
        }
    }
    if !iconHandle {
        try iconHandle := DllCall(
            "user32\GetClassLongPtrW",
            "Ptr", hwnd,
            "Int", -14, ; GCL_HICON
            "UPtr"
        )
    }
    if !iconHandle
        return 0
    ; 复制一份独立句柄供缓存托管，避免销毁目标窗口自身持有的 HICON。
    return DllCall("user32\CopyIcon", "Ptr", iconHandle, "Ptr")
}

GlobalSwitcherGetIcon(processPath, size := 50, sampleHwnd := 0, cacheKey := "") {
    global GLOBAL_SWITCHER_ICON_CACHE
    normalizedPath := GlobalSwitcherNormalizePath(processPath)
    key := (cacheKey != "" ? cacheKey : normalizedPath) ":" size
    if GLOBAL_SWITCHER_ICON_CACHE.Has(key)
        return GLOBAL_SWITCHER_ICON_CACHE[key]

    iconHandle := 0
    isUwpHost := InStr(normalizedPath, "\applicationframehost.exe") > 0
    if !isUwpHost && processPath != "" {
        try iconHandle := LoadPicture(
            processPath,
            "Icon1 w" size " h" size,
            &imageType
        )
    }
    if !iconHandle && sampleHwnd
        iconHandle := GlobalSwitcherExtractWindowIcon(sampleHwnd)

    ; 包含 0 值的负缓存，避免每次 Alt+Tab 重复尝试加载失败的图标。
    GLOBAL_SWITCHER_ICON_CACHE[key] := iconHandle
    return iconHandle
}

DestroyGlobalSwitcherIconCache() {
    global GLOBAL_SWITCHER_ICON_CACHE
    for , iconHandle in GLOBAL_SWITCHER_ICON_CACHE {
        if iconHandle
            try DllCall("user32\DestroyIcon", "Ptr", iconHandle)
    }
    GLOBAL_SWITCHER_ICON_CACHE.Clear()
}

GlobalSwitcherGetPrimaryDisplay() {
    primary := MonitorGetPrimary()
    MonitorGetWorkArea primary, &left, &top, &right, &bottom
    MonitorGet primary, &monitorLeft, &monitorTop, &monitorRight, &monitorBottom

    ; MonitorFromPoint 接收物理屏幕坐标。取主显示器内部一点，避免边界归属歧义。
    point := Buffer(8, 0)
    NumPut("Int", monitorLeft + 1, point, 0)
    NumPut("Int", monitorTop + 1, point, 4)
    monitor := DllCall(
        "user32\MonitorFromPoint",
        "Int64", NumGet(point, 0, "Int64"),
        "UInt", 2, ; MONITOR_DEFAULTTONEAREST
        "Ptr"
    )

    dpiX := 96
    dpiY := 96
    if monitor
        try DllCall(
            "shcore\GetDpiForMonitor",
            "Ptr", monitor,
            "Int", 0, ; MDT_EFFECTIVE_DPI
            "UInt*", &dpiX,
            "UInt*", &dpiY,
            "Int"
        )

    return {
        WorkArea: {Left: left, Top: top, Right: right, Bottom: bottom},
        DpiScale: dpiX > 0 ? dpiX / 96 : 1
    }
}

