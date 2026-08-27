#Requires AutoHotkey v2.0
#Include %A_ScriptDir%\lib\global_switcher_model.ahk

global GLOBAL_SWITCHER_ICON_CACHE := Map()

GlobalSwitcherGetIcon(processPath, size := 50) {
    global GLOBAL_SWITCHER_ICON_CACHE
    key := GlobalSwitcherNormalizePath(processPath) ":" size
    if GLOBAL_SWITCHER_ICON_CACHE.Has(key)
        return GLOBAL_SWITCHER_ICON_CACHE[key]

    iconHandle := 0
    try iconHandle := LoadPicture(
        processPath,
        "Icon1 w" size " h" size,
        &imageType
    )
    if iconHandle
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

