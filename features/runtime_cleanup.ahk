#Requires AutoHotkey v2.0

CleanupAutoHotkeyResources(exitReason, exitCode) {
    global activeAppWindowSwitcher, activeGlobalAppSwitcher

    if IsObject(activeAppWindowSwitcher)
        try activeAppWindowSwitcher.Close()
    if IsObject(activeGlobalAppSwitcher)
        try activeGlobalAppSwitcher.Close()
    try DestroyGlobalSwitcherIconCache()
    try ShutdownSwitcherGdiPlus()
}

OnExit CleanupAutoHotkeyResources

