#Requires AutoHotkey v2.0
#Include %A_ScriptDir%\config\user_config.ahk
#Include %A_ScriptDir%\lib\hotkey_registry.ahk

/*
通用多屏静态壁纸随机轮换模块（单文件自包含）。

配置项见 config/defaults.ahk（在 config/user_config.local.ahk 或 local/local_features.ahk 中覆盖）：
- WALLPAPER_ROTATOR_ENABLED: 总开关（默认 false）
- WALLPAPER_ROTATOR_INTERVAL_MINUTES: 自动切换间隔（分钟）
- WALLPAPER_ROTATOR_MONITOR_COUNT: 参与轮换的显示器数量上限（0 = 自动全部活动显示器）
- WALLPAPER_ROTATOR_ROTATE_ON_STARTUP: 启动时是否立即切换一次
- WALLPAPER_ROTATOR_OSD_ENABLED / WALLPAPER_ROTATOR_OSD_DURATION_MS: 底部居中轻提示开关与时长
- WALLPAPER_ROTATOR_DEFAULT_FOLDER: 通用兜底图片目录
- WALLPAPER_ROTATOR_MONITOR_FOLDERS: 按屏号（1/2/...，按物理坐标从左到右排序）或方向（"landscape" / "portrait"）映射目录
- USER_HOTKEYS["rotate_wallpaper"]: 一键随机切换热键（默认 Win+Alt+W）
*/

global activeWallpaperRotator := 0

class DesktopWallpaperRotator {
    static CLSID := "{C2CF3110-460E-4fc1-B9D0-8A1C0C9CC4BD}"
    static IID   := "{B92B56A9-8B55-4E14-9A89-0199BBB6F93B}"
    static EXT_REGEX := "i)\.(jpe?g|png|bmp|webp)$"
    static VD_REG_KEY := "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\VirtualDesktops"

    __New(config) {
        this.intervalMs := Max(1, Integer(config.IntervalMinutes)) * 60 * 1000
        this.monitorCount := Max(0, Integer(config.MonitorCount))
        this.osdEnabled := !!config.OsdEnabled
        this.osdDurationMs := Max(250, Integer(config.OsdDurationMs))
        this.defaultFolder := RTrim(Trim(config.DefaultFolder), "\/")
        this.monitorFolders := Map()
        if IsObject(config.MonitorFolders) {
            for k, v in config.MonitorFolders {
                cleaned := RTrim(Trim(String(v)), "\/")
                if cleaned != ""
                    this.monitorFolders[StrLower(Trim(String(k)))] := cleaned
            }
        }

        ; 按小写目录路径分别维护洗牌队列：同目录多屏共享不撞图，不同目录各自独立洗牌。
        this.queues := Map()
        this.lastShown := Map()
        this.currentMap := Map()
        this._busy := false
        this._lastTriggerTick := 0
        this._lastVdId := this._ReadCurrentVirtualDesktopId()
        this._toastGui := 0
        this._timerFn := ObjBindMethod(this, "RotateAll", "timer")
        this._vdWatchFn := ObjBindMethod(this, "_CheckVirtualDesktop")
        this._reapplyFn := ObjBindMethod(this, "ReapplyCurrent", "vd-switch")
        this._closeToastFn := ObjBindMethod(this, "CloseToast")
    }

    Start(rotateImmediately := true) {
        if rotateImmediately
            this.RotateAll("startup")
        SetTimer(this._timerFn, this.intervalMs)
        SetTimer(this._vdWatchFn, 350)
    }

    Stop() {
        SetTimer(this._timerFn, 0)
        SetTimer(this._vdWatchFn, 0)
        SetTimer(this._reapplyFn, 0)
        this.CloseToast()
    }

    RotateAll(reason := "manual") {
        now := A_TickCount
        if reason = "manual" && (now - this._lastTriggerTick) < 250
            return
        if this._busy
            return
        this._busy := true
        this._lastTriggerTick := now

        try {
            wp := ComObject(DesktopWallpaperRotator.CLSID, DesktopWallpaperRotator.IID)
            monitors := this._GetTargetMonitors(wp)
            if monitors.Length = 0
                return

            this._EnsureFillPosition(wp)

            usedInBatch := Map()
            newShown := Map()
            newCurrent := Map()
            toastParts := []

            loop monitors.Length {
                mon := monitors[A_Index]
                folder := this._ResolveFolderForMonitor(A_Index, mon.IsPortrait)
                if folder = ""
                    continue

                img := this._PickOneFromFolder(folder, usedInBatch)
                if img = ""
                    continue

                ComCall(3, wp, "wstr", mon.Id, "wstr", img) ; SetWallpaper
                imgKey := StrLower(img)
                usedInBatch[imgKey] := true
                newShown[imgKey] := true
                newCurrent[mon.Id] := img
                SplitPath(img, &fileName)
                toastParts.Push("屏" A_Index " " this._ShortenName(fileName, 26))
            }

            if newCurrent.Count = 0
                return

            this.lastShown := newShown
            this.currentMap := newCurrent
            this._lastVdId := this._ReadCurrentVirtualDesktopId()

            ; 手动切换后重置定时周期，避免刚手动换完立刻被定时器覆盖。
            if reason != "timer"
                SetTimer(this._timerFn, this.intervalMs)

            if this.osdEnabled && reason = "manual" && toastParts.Length > 0
                this._ShowBottomToast("壁纸已切换  ·  " this._Join(toastParts, "  |  "))
        } catch {
            ; 锁屏、UAC 或 Explorer 重启瞬间静默跳过，不弹窗打扰。
        } finally {
            this._busy := false
        }
    }

    ReapplyCurrent(reason := "vd-switch") {
        if this._busy || this.currentMap.Count = 0
            return
        this._busy := true
        try {
            wp := ComObject(DesktopWallpaperRotator.CLSID, DesktopWallpaperRotator.IID)
            monitors := this._GetTargetMonitors(wp)
            if monitors.Length = 0
                return

            this._EnsureFillPosition(wp)

            for _, mon in monitors {
                if !this.currentMap.Has(mon.Id)
                    continue
                desired := this.currentMap[mon.Id]
                if !FileExist(desired)
                    continue
                actual := this._GetWallpaper(wp, mon.Id)
                if StrLower(actual) != StrLower(desired)
                    ComCall(3, wp, "wstr", mon.Id, "wstr", desired) ; SetWallpaper
            }
        } catch {
            ; 忽略虚拟桌面切换瞬间的 COM 抖动。
        } finally {
            this._busy := false
        }
    }

    CloseToast() {
        SetTimer(this._closeToastFn, 0)
        if IsObject(this._toastGui) {
            try this._toastGui.Destroy()
            this._toastGui := 0
        }
    }

    _ResolveFolderForMonitor(monIndex, isPortrait) {
        idxKey := String(monIndex)
        if this.monitorFolders.Has(idxKey)
            return this.monitorFolders[idxKey]
        orientKey := isPortrait ? "portrait" : "landscape"
        if this.monitorFolders.Has(orientKey)
            return this.monitorFolders[orientKey]
        return this.defaultFolder
    }

    _GetTargetMonitors(wp) {
        monitors := []
        count := 0
        ComCall(6, wp, "uint*", &count) ; GetMonitorDevicePathCount
        loop count {
            idx := A_Index - 1
            idPtr := 0
            ComCall(5, wp, "uint", idx, "ptr*", &idPtr) ; GetMonitorDevicePathAt
            if !idPtr
                continue
            monId := StrGet(idPtr, "UTF-16")
            DllCall("ole32\CoTaskMemFree", "ptr", idPtr)

            rect := Buffer(16, 0)
            hr := ComCall(7, wp, "wstr", monId, "ptr", rect, "int") ; GetMonitorRECT
            if hr != 0
                continue
            l := NumGet(rect, 0, "int")
            t := NumGet(rect, 4, "int")
            r := NumGet(rect, 8, "int")
            b := NumGet(rect, 12, "int")
            w := r - l
            h := b - t
            if w <= 0 || h <= 0
                continue

            monitors.Push({
                Id: monId,
                Left: l,
                Top: t,
                Width: w,
                Height: h,
                IsPortrait: h > w
            })
        }

        ; 按物理位置从左到右、从上到下稳定排序，保证屏号 1/2/... 不随硬件枚举漂移。
        n := monitors.Length
        loop n - 1 {
            i := A_Index
            loop n - i {
                j := A_Index
                a := monitors[j]
                b := monitors[j + 1]
                if a.Left > b.Left || (a.Left = b.Left && a.Top > b.Top) {
                    monitors[j] := b
                    monitors[j + 1] := a
                }
            }
        }

        if this.monitorCount > 0 && monitors.Length > this.monitorCount {
            trimmed := []
            loop this.monitorCount
                trimmed.Push(monitors[A_Index])
            return trimmed
        }
        return monitors
    }

    _PickOneFromFolder(folder, usedInBatch) {
        folderKey := StrLower(folder)
        refillCount := 0
        fallback := ""

        loop {
            if !this.queues.Has(folderKey) || this.queues[folderKey].Length = 0 {
                if refillCount >= 2
                    break
                this._RefillQueue(folder, folderKey, usedInBatch)
                refillCount += 1
                if !this.queues.Has(folderKey) || this.queues[folderKey].Length = 0
                    break
            }

            candidate := this.queues[folderKey].Pop()
            if !FileExist(candidate)
                continue

            candKey := StrLower(candidate)
            if usedInBatch.Has(candKey) {
                if fallback = ""
                    fallback := candidate
                continue
            }
            return candidate
        }
        return fallback
    }

    _RefillQueue(folder, folderKey, excludeMap) {
        files := []
        if DirExist(folder) {
            loop files, folder "\*.*", "FR" {
                if RegExMatch(A_LoopFileName, DesktopWallpaperRotator.EXT_REGEX)
                    files.Push(A_LoopFileFullPath)
            }
        }
        if files.Length = 0 {
            this.queues[folderKey] := []
            return
        }

        ; Fisher-Yates 均匀洗牌
        i := files.Length
        while i > 1 {
            j := Random(1, i)
            tmp := files[i]
            files[i] := files[j]
            files[j] := tmp
            i -= 1
        }

        ; 尽量避免新队列最先弹出的图片与上一轮或本批已选图片重叠。
        avoidCount := Min(4, files.Length)
        if files.Length > avoidCount {
            loop avoidCount {
                tailIdx := files.Length - A_Index + 1
                path := files[tailIdx]
                pathKey := StrLower(path)
                if this.lastShown.Has(pathKey) || excludeMap.Has(pathKey) {
                    swapIdx := Random(1, files.Length - avoidCount)
                    files[tailIdx] := files[swapIdx]
                    files[swapIdx] := path
                }
            }
        }
        this.queues[folderKey] := files
    }

    _ShowBottomToast(text) {
        this.CloseToast()

        isDark := this._IsDarkTheme()
        bgColor := isDark ? "202020" : "F3F3F3"
        fgColor := isDark ? "F3F3F3" : "1B1B1B"

        toast := Gui("+AlwaysOnTop -Caption +ToolWindow +E0x08000000", "壁纸切换提示")
        toast.BackColor := bgColor
        toast.MarginX := 20
        toast.MarginY := 11
        toast.SetFont("s10 w500 c" fgColor, "Segoe UI Variable Text")
        toast.AddText("Center +0x200", text)

        try {
            cornerPref := 2 ; DWMWCP_ROUND
            DllCall("dwmapi\DwmSetWindowAttribute", "ptr", toast.Hwnd, "uint", 33, "int*", &cornerPref, "uint", 4)
            darkFlag := isDark ? 1 : 0
            DllCall("dwmapi\DwmSetWindowAttribute", "ptr", toast.Hwnd, "uint", 20, "int*", &darkFlag, "uint", 4)
            borderColor := isDark ? 0x00454545 : 0x00D0D0D0
            DllCall("dwmapi\DwmSetWindowAttribute", "ptr", toast.Hwnd, "uint", 34, "uint*", &borderColor, "uint", 4)
        }
        try WinSetTransparent(235, toast.Hwnd)

        toast.Show("Hide")
        WinGetPos(, , &physW, &physH, toast.Hwnd)
        MonitorGetWorkArea(MonitorGetPrimary(), &wl, &wt, &wr, &wb)
        dpiScale := A_ScreenDPI / 96.0
        x := wl + Floor((wr - wl - physW) / 2)
        y := wb - physH - Round(42 * dpiScale)

        toast.Show("x" x " y" y " NoActivate")
        this._toastGui := toast
        SetTimer(this._closeToastFn, -this.osdDurationMs)
    }

    _IsDarkTheme() {
        try {
            return RegRead("HKCU\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize", "AppsUseLightTheme") = 0
        } catch {
            return true
        }
    }

    _ShortenName(name, maxLen := 26) {
        if StrLen(name) <= maxLen
            return name
        return SubStr(name, 1, maxLen - 3) "..."
    }

    _CheckVirtualDesktop() {
        if this._busy || this.currentMap.Count = 0
            return
        vdId := this._ReadCurrentVirtualDesktopId()
        if vdId != "" && vdId != this._lastVdId {
            this._lastVdId := vdId
            SetTimer(this._reapplyFn, -150)
        }
    }

    _ReadCurrentVirtualDesktopId() {
        try {
            return RegRead(DesktopWallpaperRotator.VD_REG_KEY, "CurrentVirtualDesktop")
        } catch {
            return ""
        }
    }

    _EnsureFillPosition(wp) {
        pos := 0
        ComCall(11, wp, "int*", &pos) ; GetPosition
        if pos != 4
            ComCall(10, wp, "int", 4) ; SetPosition(DWPOS_FILL)
    }

    _GetWallpaper(wp, monId) {
        wpPtr := 0
        ComCall(4, wp, "wstr", monId, "ptr*", &wpPtr, "int") ; GetWallpaper
        if !wpPtr
            return ""
        path := StrGet(wpPtr, "UTF-16")
        DllCall("ole32\CoTaskMemFree", "ptr", wpPtr)
        return path
    }

    _Join(arr, sep) {
        res := ""
        for idx, item in arr
            res .= (idx > 1 ? sep : "") item
        return res
    }
}

InitializeWallpaperRotator() {
    global activeWallpaperRotator
    global WALLPAPER_ROTATOR_ENABLED, WALLPAPER_ROTATOR_INTERVAL_MINUTES
    global WALLPAPER_ROTATOR_MONITOR_COUNT, WALLPAPER_ROTATOR_ROTATE_ON_STARTUP
    global WALLPAPER_ROTATOR_OSD_ENABLED, WALLPAPER_ROTATOR_OSD_DURATION_MS
    global WALLPAPER_ROTATOR_DEFAULT_FOLDER, WALLPAPER_ROTATOR_MONITOR_FOLDERS

    if IsObject(activeWallpaperRotator) {
        try activeWallpaperRotator.Stop()
        activeWallpaperRotator := 0
    }
    if !WALLPAPER_ROTATOR_ENABLED
        return

    activeWallpaperRotator := DesktopWallpaperRotator({
        IntervalMinutes: WALLPAPER_ROTATOR_INTERVAL_MINUTES,
        MonitorCount: WALLPAPER_ROTATOR_MONITOR_COUNT,
        OsdEnabled: WALLPAPER_ROTATOR_OSD_ENABLED,
        OsdDurationMs: WALLPAPER_ROTATOR_OSD_DURATION_MS,
        DefaultFolder: WALLPAPER_ROTATOR_DEFAULT_FOLDER,
        MonitorFolders: WALLPAPER_ROTATOR_MONITOR_FOLDERS
    })
    activeWallpaperRotator.Start(WALLPAPER_ROTATOR_ROTATE_ON_STARTUP)
}

TriggerWallpaperRotation() {
    global activeWallpaperRotator, WALLPAPER_ROTATOR_ENABLED
    if !WALLPAPER_ROTATOR_ENABLED
        return
    if !IsObject(activeWallpaperRotator)
        InitializeWallpaperRotator()
    if IsObject(activeWallpaperRotator)
        activeWallpaperRotator.RotateAll("manual")
}

RegisterConfiguredHotkey("rotate_wallpaper", (*) => TriggerWallpaperRotation())
; 延迟到自动执行段末尾（包含 local_features.ahk）之后初始化，使两处配置覆盖均生效。
SetTimer(InitializeWallpaperRotator, -1)
