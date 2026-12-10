#Requires AutoHotkey v2.0

CleanupAutoHotkeyResources(exitReason, exitCode) {
    global activeAppWindowSwitcher, activeGlobalAppSwitcher
    global activeVirtualDesktopPanel, activeVirtualDesktopOsd

    if IsObject(activeAppWindowSwitcher)
        try activeAppWindowSwitcher.Close()
    if IsObject(activeGlobalAppSwitcher)
        try activeGlobalAppSwitcher.Close()
    if IsObject(activeVirtualDesktopPanel)
        try activeVirtualDesktopPanel.Close()
    if IsObject(activeVirtualDesktopOsd)
        try activeVirtualDesktopOsd.Close()
    try DestroyGlobalSwitcherIconCache()
    try DestroyVirtualDesktopWallpaperCache()
    try ShutdownSwitcherGdiPlus()
}

OnExit CleanupAutoHotkeyResources

