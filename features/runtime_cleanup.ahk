#Requires AutoHotkey v2.0

CleanupAutoHotkeyResources(exitReason, exitCode) {
    global activeAppWindowSwitcher, activeGlobalAppSwitcher
    global activeVirtualDesktopPanel, activeVirtualDesktopOsd
    global activeHotkeyCheatsheet, activeWallpaperRotator, activePrivacyCurtain

    if IsObject(activeAppWindowSwitcher)
        try activeAppWindowSwitcher.Close()
    if IsObject(activeGlobalAppSwitcher)
        try activeGlobalAppSwitcher.Close()
    if IsObject(activeVirtualDesktopPanel)
        try activeVirtualDesktopPanel.Close()
    if IsObject(activeVirtualDesktopOsd)
        try activeVirtualDesktopOsd.Close()
    if IsSet(activeHotkeyCheatsheet) && IsObject(activeHotkeyCheatsheet)
        try activeHotkeyCheatsheet.Close()
    if IsSet(activeWallpaperRotator) && IsObject(activeWallpaperRotator)
        try activeWallpaperRotator.Stop()
    if IsSet(activePrivacyCurtain) && IsObject(activePrivacyCurtain)
        try activePrivacyCurtain.Close(false)
    try CurtainGpu.Reset()
    try DestroyGlobalSwitcherIconCache()
    try DestroyVirtualDesktopWallpaperCache()
    try ShutdownSwitcherGdiPlus()
}

OnExit CleanupAutoHotkeyResources

