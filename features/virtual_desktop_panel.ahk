#Requires AutoHotkey v2.0
#Include %A_ScriptDir%\config\user_config.ahk
#Include %A_ScriptDir%\lib\window_activation.ahk
#Include %A_ScriptDir%\lib\virtual_desktop_model.ahk
#Include %A_ScriptDir%\lib\switcher_appearance.ahk
#Include %A_ScriptDir%\lib\dwm_thumbnail.ahk
#Include %A_ScriptDir%\lib\global_switcher_resources.ahk
#Include %A_ScriptDir%\lib\switcher_search.ahk

global activeVirtualDesktopPanel := 0
global activeVirtualDesktopOsd := 0
global VIRTUAL_DESKTOP_WALLPAPER_CACHE := Map()

IsVirtualDesktopPanelEnabled(*) {
    global VIRTUAL_DESKTOP_PANEL_ENABLED
    return VIRTUAL_DESKTOP_PANEL_ENABLED
}

IsVirtualDesktopPanelOpen() {
    global activeVirtualDesktopPanel
    return IsObject(activeVirtualDesktopPanel)
        && !activeVirtualDesktopPanel.Closed
}

IsVirtualDesktopPanelFocused() {
    global activeVirtualDesktopPanel
    return IsVirtualDesktopPanelOpen()
        && activeVirtualDesktopPanel.IsOwnedWindow(WinExist("A"))
}

IsVirtualDesktopPanelModalOpen() {
    global activeVirtualDesktopPanel
    return IsVirtualDesktopPanelOpen() && activeVirtualDesktopPanel.ModalOpen
}

IsVirtualDesktopPanelSearchOpen() {
    global activeVirtualDesktopPanel
    return IsVirtualDesktopPanelOpen() && activeVirtualDesktopPanel.SearchMode
}

DestroyVirtualDesktopWallpaperCache() {
    global VIRTUAL_DESKTOP_WALLPAPER_CACHE
    for , bmp in VIRTUAL_DESKTOP_WALLPAPER_CACHE {
        if bmp
            try DllCall("gdiplus\GdipDisposeImage", "Ptr", bmp)
    }
    VIRTUAL_DESKTOP_WALLPAPER_CACHE.Clear()
}

VdAddRoundedRectPath(path, x, y, w, h, radius) {
    r := Min(radius, w / 2.0, h / 2.0)
    d := r * 2.0
    DllCall("gdiplus\GdipAddPathArc", "Ptr", path, "Float", x, "Float", y, "Float", d, "Float", d, "Float", 180.0, "Float", 90.0)
    DllCall("gdiplus\GdipAddPathArc", "Ptr", path, "Float", x + w - d, "Float", y, "Float", d, "Float", d, "Float", 270.0, "Float", 90.0)
    DllCall("gdiplus\GdipAddPathArc", "Ptr", path, "Float", x + w - d, "Float", y + h - d, "Float", d, "Float", d, "Float", 0.0, "Float", 90.0)
    DllCall("gdiplus\GdipAddPathArc", "Ptr", path, "Float", x, "Float", y + h - d, "Float", d, "Float", d, "Float", 90.0, "Float", 90.0)
    DllCall("gdiplus\GdipClosePathFigure", "Ptr", path)
}

; 按路径与目标物理尺寸缓存已缩放的壁纸 GDI+ Bitmap，避免每次呼出重复解码大图。
VdGetCachedWallpaperBitmap(wallpaperPath, physW, physH) {
    global VIRTUAL_DESKTOP_WALLPAPER_CACHE
    if wallpaperPath = "" || !FileExist(wallpaperPath) || !EnsureSwitcherGdiPlus()
        return 0

    key := StrLower(wallpaperPath) "|" physW "x" physH
    if VIRTUAL_DESKTOP_WALLPAPER_CACHE.Has(key)
        return VIRTUAL_DESKTOP_WALLPAPER_CACHE[key]

    srcImg := 0
    scaledBmp := 0
    graphics := 0
    try {
        if DllCall("gdiplus\GdipLoadImageFromFile", "WStr", wallpaperPath, "Ptr*", &srcImg, "Int") != 0 || !srcImg {
            VIRTUAL_DESKTOP_WALLPAPER_CACHE[key] := 0
            return 0
        }
        srcW := 0
        srcH := 0
        DllCall("gdiplus\GdipGetImageWidth", "Ptr", srcImg, "UInt*", &srcW, "Int")
        DllCall("gdiplus\GdipGetImageHeight", "Ptr", srcImg, "UInt*", &srcH, "Int")
        if srcW <= 0 || srcH <= 0 {
            VIRTUAL_DESKTOP_WALLPAPER_CACHE[key] := 0
            return 0
        }

        if DllCall("gdiplus\GdipCreateBitmapFromScan0", "Int", physW, "Int", physH, "Int", 0, "Int", 0x26200A, "Ptr", 0, "Ptr*", &scaledBmp, "Int") != 0 {
            VIRTUAL_DESKTOP_WALLPAPER_CACHE[key] := 0
            return 0
        }
        if DllCall("gdiplus\GdipGetImageGraphicsContext", "Ptr", scaledBmp, "Ptr*", &graphics, "Int") != 0 {
            DllCall("gdiplus\GdipDisposeImage", "Ptr", scaledBmp)
            VIRTUAL_DESKTOP_WALLPAPER_CACHE[key] := 0
            return 0
        }

        DllCall("gdiplus\GdipSetInterpolationMode", "Ptr", graphics, "Int", 7) ; HighQualityBicubic
        DllCall("gdiplus\GdipSetPixelOffsetMode", "Ptr", graphics, "Int", 4)
        scale := Max(physW / srcW, physH / srcH)
        cropW := physW / scale
        cropH := physH / scale
        cropX := (srcW - cropW) / 2.0
        cropY := (srcH - cropH) / 2.0
        DllCall(
            "gdiplus\GdipDrawImageRectRect",
            "Ptr", graphics,
            "Ptr", srcImg,
            "Float", 0.0, "Float", 0.0, "Float", physW * 1.0, "Float", physH * 1.0,
            "Float", cropX, "Float", cropY, "Float", cropW, "Float", cropH,
            "Int", 2,
            "Ptr", 0, "Ptr", 0, "Ptr", 0,
            "Int"
        )
        VIRTUAL_DESKTOP_WALLPAPER_CACHE[key] := scaledBmp
        return scaledBmp
    } finally {
        if graphics
            DllCall("gdiplus\GdipDeleteGraphics", "Ptr", graphics)
        if srcImg
            DllCall("gdiplus\GdipDisposeImage", "Ptr", srcImg)
    }
}

; 用 GDI+ 绘制多显示器虚拟桌面缩略图：每个显示器并排显示壁纸 + 真实比例微缩窗口 + 应用图标。
VdRenderDesktopPreviewIcon(desktop, monitors, logicalW, logicalH, isDark, dpiScale := 1) {
    if !EnsureSwitcherGdiPlus()
        return 0

    physW := Max(24, Round(logicalW * dpiScale))
    physH := Max(20, Round(logicalH * dpiScale))
    bitmap := 0
    graphics := 0
    hIcon := 0

    try {
        if DllCall(
            "gdiplus\GdipCreateBitmapFromScan0",
            "Int", physW,
            "Int", physH,
            "Int", 0,
            "Int", 0x26200A,
            "Ptr", 0,
            "Ptr*", &bitmap,
            "Int"
        ) != 0
            return 0

        if DllCall("gdiplus\GdipGetImageGraphicsContext", "Ptr", bitmap, "Ptr*", &graphics, "Int") != 0
            return 0

        DllCall("gdiplus\GdipGraphicsClear", "Ptr", graphics, "UInt", 0)
        DllCall("gdiplus\GdipSetSmoothingMode", "Ptr", graphics, "Int", 4)
        DllCall("gdiplus\GdipSetInterpolationMode", "Ptr", graphics, "Int", 7)
        DllCall("gdiplus\GdipSetPixelOffsetMode", "Ptr", graphics, "Int", 4)

        monCount := Min(Max(1, monitors.Length), 3)
        monGap := monCount > 1 ? Round(5 * dpiScale) : 0
        inset := Max(1.0, 1.0 * dpiScale)
        availW := Max(12.0, physW - inset * 2.0 - monGap * (monCount - 1))
        monW := Floor(availW / monCount)
        monH := Max(12, Floor(physH - inset * 2.0))

        ; 保持近似 16:9 显示器比例，多屏时垂直居中。
        idealH := Round(monW * 0.62)
        drawMonH := monCount > 1 ? Min(monH, Max(Round(monH * 0.80), idealH)) : monH
        monTopY := inset + Floor((monH - drawMonH) / 2.0)

        wallBmp := VdGetCachedWallpaperBitmap(desktop.WallpaperPath, Max(16, monW), Max(16, drawMonH))

        ; 按显示器拆分非最小化窗口，保留原始 Z 序。
        monWindows := []
        Loop monCount
            monWindows.Push([])
        for win in desktop.Windows {
            if win.IsMinimized
                continue
            mIdx := win.HasOwnProp("MonitorOrder") ? Min(Max(1, win.MonitorOrder), monCount) : 1
            if monWindows[mIdx].Length < 8
                monWindows[mIdx].Push(win)
        }

        fallbackBrush := 0
        winBodyBrush := 0
        winTitleBrush := 0
        winBorderPen := 0
        taskbarBrush := 0
        bezelPen := 0
        try {
            DllCall("gdiplus\GdipCreateSolidFill", "UInt", isDark ? 0xFF232832 : 0xFFDCE4EE, "Ptr*", &fallbackBrush, "Int")
            DllCall("gdiplus\GdipCreateSolidFill", "UInt", isDark ? 0xE622252B : 0xF0FFFFFF, "Ptr*", &winBodyBrush, "Int")
            DllCall("gdiplus\GdipCreateSolidFill", "UInt", isDark ? 0xF230353E : 0xF5E9EDF2, "Ptr*", &winTitleBrush, "Int")
            DllCall("gdiplus\GdipCreatePen1", "UInt", isDark ? 0x66FFFFFF : 0x44000000, "Float", Max(1.0, 0.8 * dpiScale), "Int", 2, "Ptr*", &winBorderPen, "Int")
            DllCall("gdiplus\GdipCreateSolidFill", "UInt", isDark ? 0x99121212 : 0xAAF3F3F3, "Ptr*", &taskbarBrush, "Int")
            DllCall("gdiplus\GdipCreatePen1", "UInt", isDark ? 0x3AFFFFFF : 0x2A000000, "Float", Max(1.0, 0.9 * dpiScale), "Int", 2, "Ptr*", &bezelPen, "Int")

            Loop monCount {
                mIdx := A_Index
                mon := monitors[mIdx]
                mx := inset + (mIdx - 1) * (monW + monGap)
                my := monTopY

                monPath := 0
                if DllCall("gdiplus\GdipCreatePath", "Int", 0, "Ptr*", &monPath, "Int") != 0
                    continue
                try {
                    VdAddRoundedRectPath(monPath, mx, my, monW * 1.0, drawMonH * 1.0, 5.0 * dpiScale)
                    DllCall("gdiplus\GdipSetClipPath", "Ptr", graphics, "Ptr", monPath, "Int", 0)

                    if wallBmp
                        DllCall("gdiplus\GdipDrawImageRectI", "Ptr", graphics, "Ptr", wallBmp, "Int", Round(mx), "Int", Round(my), "Int", monW, "Int", drawMonH, "Int")
                    else if fallbackBrush
                        DllCall("gdiplus\GdipFillPath", "Ptr", graphics, "Ptr", fallbackBrush, "Ptr", monPath)

                    ; 从后往前按 Z 序绘制该显示器上的微缩窗口
                    barH := Max(3.0, 4.0 * dpiScale)
                    usableH := Max(8.0, drawMonH - barH)
                    list := monWindows[mIdx]
                    idx := list.Length
                    while idx >= 1 {
                        win := list[idx]
                        idx -= 1
                        b := win.Bounds
                        relX := (b.X - mon.Left) / mon.Width
                        relY := (b.Y - mon.Top) / mon.Height
                        relW := b.Width / mon.Width
                        relH := b.Height / mon.Height

                        clampedLeft := Min(0.92, Max(0.0, relX))
                        clampedTop := Min(0.88, Max(0.0, relY))
                        clampedRight := Max(clampedLeft + 0.18, Min(1.0, relX + relW))
                        clampedBottom := Max(clampedTop + 0.22, Min(1.0, relY + relH))

                        padWin := Max(1.5, 1.5 * dpiScale)
                        wx := mx + clampedLeft * monW + padWin
                        wy := my + clampedTop * usableH + padWin
                        ww := Max(14.0 * dpiScale, (clampedRight - clampedLeft) * monW - padWin * 2.0)
                        wh := Max(12.0 * dpiScale, (clampedBottom - clampedTop) * usableH - padWin * 2.0)
                        if wx + ww > mx + monW - padWin
                            ww := Max(10.0 * dpiScale, mx + monW - padWin - wx)
                        if wy + wh > my + usableH - padWin
                            wh := Max(10.0 * dpiScale, my + usableH - padWin - wy)

                        winPath := 0
                        if DllCall("gdiplus\GdipCreatePath", "Int", 0, "Ptr*", &winPath, "Int") = 0 {
                            try {
                                VdAddRoundedRectPath(winPath, wx, wy, ww, wh, 3.0 * dpiScale)
                                if winBodyBrush
                                    DllCall("gdiplus\GdipFillPath", "Ptr", graphics, "Ptr", winBodyBrush, "Ptr", winPath)
                                if winTitleBrush {
                                    tbH := Min(wh * 0.28, Max(3.0, 4.0 * dpiScale))
                                    DllCall("gdiplus\GdipFillRectangle", "Ptr", graphics, "Ptr", winTitleBrush, "Float", wx + 1.0, "Float", wy + 1.0, "Float", Max(2.0, ww - 2.0), "Float", tbH)
                                }
                                if winBorderPen
                                    DllCall("gdiplus\GdipDrawPath", "Ptr", graphics, "Ptr", winBorderPen, "Ptr", winPath)
                            } finally {
                                DllCall("gdiplus\GdipDeletePath", "Ptr", winPath)
                            }
                        }

                        ; 在微缩窗口中央绘制应用图标
                        iconSz := Min(Round(16 * dpiScale), Floor(Min(ww, wh) * 0.58))
                        if iconSz >= 8 {
                            appIcon := GlobalSwitcherGetIcon(win.ProcessPath, Max(32, Round(iconSz)), win.Hwnd, win.AppKey)
                            if appIcon {
                                iconBmp := 0
                                if DllCall("gdiplus\GdipCreateBitmapFromHICON", "Ptr", appIcon, "Ptr*", &iconBmp, "Int") = 0 && iconBmp {
                                    try {
                                        ix := Round(wx + (ww - iconSz) / 2.0)
                                        iy := Round(wy + (wh - iconSz) / 2.0 + 1.0 * dpiScale)
                                        DllCall("gdiplus\GdipDrawImageRectI", "Ptr", graphics, "Ptr", iconBmp, "Int", ix, "Int", iy, "Int", iconSz, "Int", iconSz, "Int")
                                    } finally {
                                        DllCall("gdiplus\GdipDisposeImage", "Ptr", iconBmp)
                                    }
                                }
                            }
                        }
                    }

                    ; 底部任务栏条
                    if taskbarBrush
                        DllCall("gdiplus\GdipFillRectangle", "Ptr", graphics, "Ptr", taskbarBrush, "Float", mx, "Float", my + drawMonH - barH, "Float", monW * 1.0, "Float", barH)

                    DllCall("gdiplus\GdipResetClip", "Ptr", graphics)
                    if bezelPen
                        DllCall("gdiplus\GdipDrawPath", "Ptr", graphics, "Ptr", bezelPen, "Ptr", monPath)
                } finally {
                    DllCall("gdiplus\GdipDeletePath", "Ptr", monPath)
                }
            }
        } finally {
            if bezelPen
                DllCall("gdiplus\GdipDeletePen", "Ptr", bezelPen)
            if taskbarBrush
                DllCall("gdiplus\GdipDeleteBrush", "Ptr", taskbarBrush)
            if winBorderPen
                DllCall("gdiplus\GdipDeletePen", "Ptr", winBorderPen)
            if winTitleBrush
                DllCall("gdiplus\GdipDeleteBrush", "Ptr", winTitleBrush)
            if winBodyBrush
                DllCall("gdiplus\GdipDeleteBrush", "Ptr", winBodyBrush)
            if fallbackBrush
                DllCall("gdiplus\GdipDeleteBrush", "Ptr", fallbackBrush)
        }

        DllCall("gdiplus\GdipCreateHICONFromBitmap", "Ptr", bitmap, "Ptr*", &hIcon, "Int")
        return hIcon
    } finally {
        if graphics
            DllCall("gdiplus\GdipDeleteGraphics", "Ptr", graphics)
        if bitmap
            DllCall("gdiplus\GdipDisposeImage", "Ptr", bitmap)
    }
}

VdCreatePlusIcon(logicalWidth, logicalHeight, isDark, dpiScale := 1) {
    if !EnsureSwitcherGdiPlus()
        return 0

    physW := Max(12, Round(logicalWidth * dpiScale))
    physH := Max(12, Round(logicalHeight * dpiScale))
    bitmap := 0
    graphics := 0
    pen := 0
    hIcon := 0

    try {
        if DllCall(
            "gdiplus\GdipCreateBitmapFromScan0",
            "Int", physW,
            "Int", physH,
            "Int", 0,
            "Int", 0x26200A,
            "Ptr", 0,
            "Ptr*", &bitmap,
            "Int"
        ) != 0
            return 0

        if DllCall("gdiplus\GdipGetImageGraphicsContext", "Ptr", bitmap, "Ptr*", &graphics, "Int") != 0
            return 0

        DllCall("gdiplus\GdipGraphicsClear", "Ptr", graphics, "UInt", 0)
        DllCall("gdiplus\GdipSetSmoothingMode", "Ptr", graphics, "Int", 4)
        DllCall("gdiplus\GdipSetPixelOffsetMode", "Ptr", graphics, "Int", 4)

        strokeArgb := isDark ? 0xD8F0F0F0 : 0xCC222222
        strokeWidth := Max(1.8, 2.0 * dpiScale)
        if DllCall("gdiplus\GdipCreatePen1", "UInt", strokeArgb, "Float", strokeWidth, "Int", 2, "Ptr*", &pen, "Int") = 0 {
            DllCall("gdiplus\GdipSetPenStartCap", "Ptr", pen, "Int", 2)
            DllCall("gdiplus\GdipSetPenEndCap", "Ptr", pen, "Int", 2)

            cx := physW / 2.0
            cy := physH / 2.0
            arm := 6.5 * dpiScale
            DllCall("gdiplus\GdipDrawLine", "Ptr", graphics, "Ptr", pen, "Float", cx - arm, "Float", cy, "Float", cx + arm, "Float", cy)
            DllCall("gdiplus\GdipDrawLine", "Ptr", graphics, "Ptr", pen, "Float", cx, "Float", cy - arm, "Float", cx, "Float", cy + arm)
        }

        DllCall("gdiplus\GdipCreateHICONFromBitmap", "Ptr", bitmap, "Ptr*", &hIcon, "Int")
        return hIcon
    } finally {
        if pen
            DllCall("gdiplus\GdipDeletePen", "Ptr", pen)
        if graphics
            DllCall("gdiplus\GdipDeleteGraphics", "Ptr", graphics)
        if bitmap
            DllCall("gdiplus\GdipDisposeImage", "Ptr", bitmap)
    }
}

/*
三层虚拟桌面切换面板：
- 第 1 层（顶部）：类原生 Win+Tab 的虚拟桌面壁纸缩略卡片条（编号、名称、当前标记、+ 新建）。
- 第 2 层（中部）：当前选中桌面的 Alt+Tab 同款大图标条（始终显示，随第 1 层实时切换）。
- 第 3 层（底部）：按需展开的选中应用窗口预览区（按 Space 进入应用/窗口选择后出现，Enter 跨桌面直达窗口）。
*/
class VirtualDesktopPanel {
    __New(snapshot, initialMode := "overview") {
        this.Snapshot := snapshot
        this.Desktops := snapshot.Desktops
        this.OriginHwnd := snapshot.OriginHwnd
        this.InitialMode := (initialMode = "strip") ? "strip" : "overview"
        this.SelectedDesktopIndex := Min(Max(1, snapshot.CurrentNum), this.Desktops.Length)
        this.SelectedAppIndex := 1
        this.SelectedWindowIndex := 1
        this.PreviewPageSize := 8
        this.PreviewPageStart := 1
        ; 三层焦点："desktops" -> "apps"（按 Space 展开第 3 层） -> "windows"（按 j/↓ 深入具体窗口）
        this.FocusLayer := "desktops"
        this.AppPreviewExpanded := false
        this.Closed := false
        this.ModalOpen := false
        this.SearchMode := false
        this.SearchQuery := ""
        this.SearchItems := []
        this.SearchSelectedIndex := 1
        this.SearchScrollStart := 1
        this.SearchMaxVisibleRows := 7
        this.SearchGui := 0
        this.SearchEdit := 0
        this.SearchCountText := 0
        this.SearchEmptyLabel := 0
        this.SearchFooterBar := 0
        this.SearchFooterDivider := 0
        this.SearchIconHandle := 0
        this.SearchPreviewDivider := 0
        this.SearchPreviewCard := 0
        this.SearchPreviewIcon := 0
        this.SearchPreviewFallbackText := 0
        this.SearchPreviewTitle := 0
        this.SearchPreviewMeta := 0
        this.SearchPreviewThumbnail := 0
        this.SearchPreviewHwnd := 0
        this.SearchPreviewIconKey := ""
        this.SearchRowSlots := []
        this.SearchDebounceTimer := ObjBindMethod(this, "ApplySearchFilter")

        ; 第 1 层：虚拟桌面缩略图几何参数（多显示器时加宽卡片，并排展示各屏微缩窗口）
        this.Monitors := snapshot.Monitors
        isMultiMonitor := this.Monitors.Length >= 2
        this.DesktopVisibleStart := 1
        this.DesktopVisibleCount := 1
        this.HasPrevDesktops := false
        this.HasNextDesktops := false
        this.CardWidth := isMultiMonitor ? 212 : 172
        this.CardHeight := isMultiMonitor ? 114 : 122
        this.ThumbWidth := this.CardWidth - 12
        this.ThumbHeight := isMultiMonitor ? 76 : 86
        this.CardGap := 10
        this.AddCardWidth := 42
        this.OverflowWidth := 32
        this.Padding := 14

        ; 第 2 层：Alt+Tab 同款应用图标条几何参数
        this.AppVisibleStart := 1
        this.AppVisibleCount := 0
        this.HasPrevApps := false
        this.HasNextApps := false
        this.AppIconSize := 50
        this.AppItemWidth := 76
        this.AppItemHeight := 70
        this.AppBarPadding := 12
        this.AppOverflowWidth := 38

        ; 控件槽位与资源
        this.DesktopSlots := []
        this.DesktopCards := []
        this.LeftDesktopOverflow := 0
        this.RightDesktopOverflow := 0
        this.AddBgControl := 0
        this.AddIconControl := 0
        this.HintBar := 0
        this.HintText := 0

        this.AppBarGui := 0
        this.AppSlots := []
        this.AppEmptyLabel := 0
        this.LeftAppOverflow := 0
        this.RightAppOverflow := 0

        this.PreviewGui := 0
        this.PreviewSlots := []
        this.PreviewCards := []
        this.Thumbnails := []
        this.PreviewColumns := 1
        this.PreviewRows := 1

        this.OwnedIcons := []
        this.DynamicThumbIcons := []

        this.DesktopOutline := 0
        this.AppOutline := 0
        this.PreviewOutline := 0
        this.DesktopAnimation := {Initialized: false, Active: false}
        this.AppAnimation := {Initialized: false, Active: false}
        this.PreviewAnimation := {Initialized: false, Active: false}
        this.DesktopAnimation.Timer := ObjBindMethod(this, "AnimateOutline", this.DesktopAnimation)
        this.AppAnimation.Timer := ObjBindMethod(this, "AnimateOutline", this.AppAnimation)
        this.PreviewAnimation.Timer := ObjBindMethod(this, "AnimateOutline", this.PreviewAnimation)

        this.FocusWatcher := ObjBindMethod(this, "WatchFocus")
        this.RefreshTimer := 0
        this.PendingCloses := Map()
        this.CloseWatcher := ObjBindMethod(this, "WatchPendingCloses")
        this.FocusCheckReadyAt := 0

        this.Theme := GetWindowSwitcherTheme()
        primaryDisplay := GlobalSwitcherGetPrimaryDisplay()
        this.WorkArea := primaryDisplay.WorkArea
        this.DpiScale := primaryDisplay.DpiScale

        this.Window := Gui("+AlwaysOnTop -Caption +ToolWindow", "虚拟桌面切换面板")
        this.Window.BackColor := GetWindowSwitcherBackColor(this.Theme)
        this.Window.MarginX := 0
        this.Window.MarginY := 0
        this.Window.OnEvent("Escape", ObjBindMethod(this, "Cancel"))
        ApplyWindowSwitcherBackdrop(this.Window.Hwnd, this.Theme.IsDark)

        this.EnsureDesktopVisible()
        this.BuildDesktopStrip()
    }

    Show() {
        if this.Closed
            return
        this.PositionAndShowDesktopStrip(true)
        this.CreateDesktopOutline()
        this.UpdateDesktopSelection()
        if this.InitialMode = "overview"
            this.BuildAndShowAppBar(true)
        this.FocusCheckReadyAt := A_TickCount + 180
        SetTimer this.FocusWatcher, 60
    }

    ShouldShowAppBar() {
        return this.InitialMode = "overview" || this.AppPreviewExpanded
    }

    HideAppBar() {
        this.HideAppOutline()
        if IsObject(this.AppBarGui)
            try this.AppBarGui.Hide()
    }

    GetSelectedDesktop() {
        idx := Min(Max(1, this.SelectedDesktopIndex), this.Desktops.Length)
        return this.Desktops[idx]
    }

    GetSelectedApp() {
        desktop := this.GetSelectedDesktop()
        if desktop.Apps.Length = 0
            return 0
        idx := Min(Max(1, this.SelectedAppIndex), desktop.Apps.Length)
        return desktop.Apps[idx]
    }

    ; =========================================================================
    ; 第 1 层：虚拟桌面壁纸缩略卡片条
    ; =========================================================================
    EnsureDesktopVisible() {
        global VIRTUAL_DESKTOP_PANEL_VISIBLE_COUNT
        configuredMax := Max(2, Round(VIRTUAL_DESKTOP_PANEL_VISIBLE_COUNT))
        workLogicalW := Floor((this.WorkArea.Right - this.WorkArea.Left) / this.DpiScale) - 48
        fitMax := Max(2, Floor((workLogicalW - this.Padding * 2 - this.AddCardWidth - this.OverflowWidth * 2) / (this.CardWidth + this.CardGap)))
        maxVisible := Min(configuredMax, fitMax)
        this.DesktopVisibleCount := Min(this.Desktops.Length, maxVisible)
        if this.SelectedDesktopIndex < this.DesktopVisibleStart
            this.DesktopVisibleStart := this.SelectedDesktopIndex
        else if this.SelectedDesktopIndex >= this.DesktopVisibleStart + this.DesktopVisibleCount
            this.DesktopVisibleStart := this.SelectedDesktopIndex - this.DesktopVisibleCount + 1
        this.DesktopVisibleStart := Max(1, Min(this.DesktopVisibleStart, this.Desktops.Length - this.DesktopVisibleCount + 1))
        this.HasPrevDesktops := this.DesktopVisibleStart > 1
        this.HasNextDesktops := this.DesktopVisibleStart + this.DesktopVisibleCount - 1 < this.Desktops.Length
    }

    ComputeDesktopStripGeometry() {
        global VIRTUAL_DESKTOP_PANEL_SHOW_HINTS
        this.LeftDesktopOffset := this.HasPrevDesktops ? this.OverflowWidth + 6 : 0
        rightOverflowW := this.HasNextDesktops ? this.OverflowWidth + 6 : 0
        cardsW := this.DesktopVisibleCount * this.CardWidth + Max(0, this.DesktopVisibleCount - 1) * this.CardGap
        this.MainWidth := this.Padding * 2
            + this.LeftDesktopOffset
            + cardsW
            + this.CardGap + this.AddCardWidth
            + rightOverflowW
        hintArea := VIRTUAL_DESKTOP_PANEL_SHOW_HINTS ? 28 : 0
        this.MainHeight := this.Padding * 2 + this.CardHeight + hintArea
    }

    EnsureDesktopSlot(slotIndex) {
        if slotIndex <= this.DesktopSlots.Length
            return this.DesktopSlots[slotIndex]

        bg := this.Window.AddText("x0 y0 w1 h1 Hidden Background" this.Theme.Footer)
        thumb := this.Window.AddPicture("x0 y0 w" this.ThumbWidth " h" this.ThumbHeight " Hidden BackgroundTrans")
        badge := this.Window.AddText("x0 y0 w22 h19 Hidden Center 0x200 Background" this.Theme.Index)
        badge.SetFont("s8.5 Bold c" this.Theme.IndexText, "Segoe UI Variable Text")
        currTag := this.Window.AddText("x0 y0 w30 h18 Hidden Center 0x200 Background" this.Theme.Accent, "当前")
        currTag.SetFont("s7.5 Bold c" (this.Theme.IsDark ? "101010" : "FFFFFF"), "Segoe UI Variable Text")
        nameCtrl := this.Window.AddText("x0 y0 w1 h20 Hidden 0x200 0x4000 Background" this.Theme.Footer)
        nameCtrl.SetFont("s9 w600 c" this.Theme.Title, "Segoe UI Variable Text")
        countCtrl := this.Window.AddText("x0 y0 w36 h20 Hidden Right 0x200 Background" this.Theme.Footer)
        countCtrl.SetFont("s8 c" this.Theme.Meta, "Segoe UI Variable Text")

        for ctrl in [bg, thumb, badge, currTag, nameCtrl, countCtrl] {
            ctrl.OnEvent("Click", ObjBindMethod(this, "OnDesktopSlotClick", slotIndex))
            ctrl.OnEvent("ContextMenu", ObjBindMethod(this, "OnDesktopSlotRightClick", slotIndex))
        }

        slot := {
            Bg: bg,
            Thumb: thumb,
            Badge: badge,
            CurrentTag: currTag,
            Name: nameCtrl,
            Count: countCtrl
        }
        this.DesktopSlots.Push(slot)
        return slot
    }

    BuildDesktopStrip() {
        global VIRTUAL_DESKTOP_PANEL_SHOW_HINTS
        this.ComputeDesktopStripGeometry()
        this.DesktopCards := []

        ; 左侧翻页箭头
        leftY := this.Padding + Floor((this.CardHeight - 40) / 2)
        if !IsObject(this.LeftDesktopOverflow) {
            leftIcon := CreateFluentChevronIcon(-1, this.OverflowWidth - 6, 40, this.Theme.IsDark, this.DpiScale)
            if leftIcon {
                this.OwnedIcons.Push(leftIcon)
                this.LeftDesktopOverflow := this.Window.AddPicture(
                    "x0 y0 w" (this.OverflowWidth - 6) " h40 Hidden BackgroundTrans",
                    "HICON:*" leftIcon
                )
            } else {
                this.LeftDesktopOverflow := this.Window.AddText(
                    "x0 y0 w" (this.OverflowWidth - 6) " h40 Hidden Center 0x200 BackgroundTrans",
                    "‹"
                )
                this.LeftDesktopOverflow.SetFont("s16 c" this.Theme.Header, "Segoe UI Variable Text")
            }
            this.LeftDesktopOverflow.OnEvent("Click", ObjBindMethod(this, "MoveDesktop", -1))
        }
        this.LeftDesktopOverflow.Move(this.Padding + 2, leftY)
        this.LeftDesktopOverflow.Visible := this.HasPrevDesktops

        ; 桌面缩略卡片（每次重建前先回收上一批动态微缩桌面图标）
        this.ClearDynamicThumbIcons()
        Loop this.DesktopVisibleCount {
            visibleIdx := A_Index
            desktopIndex := this.DesktopVisibleStart + visibleIdx - 1
            desktop := this.Desktops[desktopIndex]
            x := this.Padding + this.LeftDesktopOffset + (visibleIdx - 1) * (this.CardWidth + this.CardGap)
            y := this.Padding
            this.UpdateDesktopSlot(visibleIdx, desktop, desktopIndex, x, y)
        }

        for slotIdx, slot in this.DesktopSlots {
            if slotIdx <= this.DesktopVisibleCount
                continue
            slot.Bg.Visible := false
            slot.Thumb.Visible := false
            slot.Badge.Visible := false
            slot.CurrentTag.Visible := false
            slot.Name.Visible := false
            slot.Count.Visible := false
        }

        ; 右侧新建桌面 "+" 卡片
        addX := this.Padding + this.LeftDesktopOffset
            + this.DesktopVisibleCount * this.CardWidth
            + Max(0, this.DesktopVisibleCount - 1) * this.CardGap
            + this.CardGap
        addY := this.Padding
        if !IsObject(this.AddBgControl) {
            this.AddBgControl := this.Window.AddText(
                "x0 y0 w" this.AddCardWidth " h" this.CardHeight " Background" this.Theme.Footer
            )
            this.AddBgControl.OnEvent("Click", ObjBindMethod(this, "CreateNewDesktop"))
            plusIcon := VdCreatePlusIcon(22, 22, this.Theme.IsDark, this.DpiScale)
            if plusIcon {
                this.OwnedIcons.Push(plusIcon)
                this.AddIconControl := this.Window.AddPicture(
                    "x0 y0 w22 h22 BackgroundTrans",
                    "HICON:*" plusIcon
                )
            } else {
                this.AddIconControl := this.Window.AddText(
                    "x0 y0 w22 h22 Center 0x200 Background" this.Theme.Footer,
                    "+"
                )
                this.AddIconControl.SetFont("s14 Bold c" this.Theme.Header, "Segoe UI Variable Text")
            }
            this.AddIconControl.OnEvent("Click", ObjBindMethod(this, "CreateNewDesktop"))
        }
        this.AddBgControl.Move(addX, addY, this.AddCardWidth, this.CardHeight)
        SetRoundedControl(this.AddBgControl.Hwnd, 10)
        this.AddIconControl.Move(
            addX + Floor((this.AddCardWidth - 22) / 2),
            addY + Floor((this.CardHeight - 22) / 2),
            22,
            22
        )
        this.AddBgControl.Visible := true
        this.AddIconControl.Visible := true

        ; 右侧翻页箭头
        rightX := addX + this.AddCardWidth + 8
        rightY := this.Padding + Floor((this.CardHeight - 40) / 2)
        if !IsObject(this.RightDesktopOverflow) {
            rightIcon := CreateFluentChevronIcon(1, this.OverflowWidth - 6, 40, this.Theme.IsDark, this.DpiScale)
            if rightIcon {
                this.OwnedIcons.Push(rightIcon)
                this.RightDesktopOverflow := this.Window.AddPicture(
                    "x0 y0 w" (this.OverflowWidth - 6) " h40 Hidden BackgroundTrans",
                    "HICON:*" rightIcon
                )
            } else {
                this.RightDesktopOverflow := this.Window.AddText(
                    "x0 y0 w" (this.OverflowWidth - 6) " h40 Hidden Center 0x200 BackgroundTrans",
                    "›"
                )
                this.RightDesktopOverflow.SetFont("s16 c" this.Theme.Header, "Segoe UI Variable Text")
            }
            this.RightDesktopOverflow.OnEvent("Click", ObjBindMethod(this, "MoveDesktop", 1))
        }
        this.RightDesktopOverflow.Move(rightX, rightY)
        this.RightDesktopOverflow.Visible := this.HasNextDesktops

        ; 底部极简提示条
        if VIRTUAL_DESKTOP_PANEL_SHOW_HINTS {
            hintY := this.Padding + this.CardHeight + 8
            hintW := this.MainWidth - this.Padding * 2
            if !IsObject(this.HintBar) {
                this.HintBar := this.Window.AddText("x0 y0 w1 h20 Background" this.Theme.Footer)
                this.HintText := this.Window.AddText(
                    "x0 y0 w1 h20 Center 0x200 0x4000 Background" this.Theme.Footer
                )
                this.HintText.SetFont("s8 c" this.Theme.Hint, "Segoe UI Variable Text")
            }
            this.HintBar.Move(this.Padding, hintY, hintW, 20)
            SetRoundedControl(this.HintBar.Hwnd, 6)
            this.HintText.Move(this.Padding + 8, hintY, hintW - 16, 20)
            this.HintText.Text := this.GetHintBarText()
            this.HintBar.Visible := true
            this.HintText.Visible := true
        }
    }

    UpdateDesktopSlot(slotIndex, desktop, desktopIndex, x, y) {
        slot := this.EnsureDesktopSlot(slotIndex)
        surfaceColor := desktop.IsCurrent ? this.Theme.SelectedFooter : this.Theme.Footer

        slot.Bg.Opt("+Background" surfaceColor)
        slot.Bg.Move(x, y, this.CardWidth, this.CardHeight)
        SetRoundedControl(slot.Bg.Hwnd, 10)
        slot.Bg.Visible := true

        ; 顶部标题栏（编号 + 桌面名 + 当前标记 + 窗口数），避免遮挡下方多屏缩略图
        headerY := y + 7
        badgeBg := desktop.IsCurrent ? this.Theme.Accent : this.Theme.Index
        badgeText := desktop.IsCurrent
            ? (this.Theme.IsDark ? "101010" : "FFFFFF")
            : this.Theme.IndexText
        slot.Badge.Opt("+Background" badgeBg)
        slot.Badge.SetFont("s8.5 Bold c" badgeText, "Segoe UI Variable Text")
        slot.Badge.Move(x + 8, headerY, 20, 19)
        slot.Badge.Text := String(desktop.Num)
        SetRoundedControl(slot.Badge.Hwnd, 5)
        slot.Badge.Visible := true

        rightReserve := desktop.IsCurrent ? 74 : 42
        slot.Name.Opt("+Background" surfaceColor)
        slot.Name.Move(x + 33, headerY, this.CardWidth - 38 - rightReserve, 19)
        slot.Name.Text := desktop.Name
        slot.Name.Visible := true

        slot.CurrentTag.Opt("+Background" surfaceColor)
        slot.CurrentTag.SetFont("s8 w600 c" this.Theme.Accent, "Segoe UI Variable Text")
        slot.CurrentTag.Move(x + this.CardWidth - 72, headerY, 30, 19)
        slot.CurrentTag.Visible := desktop.IsCurrent

        slot.Count.Opt("+Background" surfaceColor)
        slot.Count.Move(x + this.CardWidth - 42, headerY, 34, 19)
        slot.Count.Text := desktop.WindowCount > 0 ? desktop.WindowCount " 窗" : "空"
        slot.Count.Visible := true

        ; 下方多显示器实时布局缩略图（每个屏幕显示壁纸 + 微缩窗口 + 应用图标）
        thumbX := x + Floor((this.CardWidth - this.ThumbWidth) / 2)
        thumbY := y + 31
        thumbHandle := VdRenderDesktopPreviewIcon(
            desktop,
            this.Monitors,
            this.ThumbWidth,
            this.ThumbHeight,
            this.Theme.IsDark,
            this.DpiScale
        )
        slot.Thumb.Move(thumbX, thumbY, this.ThumbWidth, this.ThumbHeight)
        if thumbHandle {
            this.DynamicThumbIcons.Push(thumbHandle)
            slot.Thumb.Value := "HICON:*" thumbHandle
        }
        slot.Thumb.Visible := true

        this.DesktopCards.Push({
            DesktopIndex: desktopIndex,
            X: x,
            Y: y,
            Width: this.CardWidth,
            Height: this.CardHeight
        })
    }

    GetHintBarText() {
        if this.SearchMode
            return "跨桌面搜索：继续输入过滤 · Alt+j/k 或 ↑/↓ 选择 · Enter 直达 · Alt+q 关窗 · Esc 关闭面板"
        if this.FocusLayer = "desktops"
            return "直接打字搜索 · Alt+h/l 选桌面 · Space 选应用 · Enter 切桌面 · 1-9 直达 · Alt+m 移窗 · Alt+n 新建 · Alt+x 删除 · Alt+r 改名"
        if this.FocusLayer = "apps"
            return "直接打字搜索 · Alt+h/l 选应用 · Alt+j/↓ 选窗口 · Enter 直达 · Alt+q 关窗 · Alt+k/↑ 或 Space 返回桌面"
        app := this.GetSelectedApp()
        pageHint := ""
        if IsObject(app) && app.Windows.Length > this.PreviewPageSize {
            curPage := Floor((this.SelectedWindowIndex - 1) / this.PreviewPageSize) + 1
            totalPages := Ceil(app.Windows.Length / this.PreviewPageSize)
            pageHint := " · 第 " curPage "/" totalPages " 页"
        }
        return "直接打字搜索 · Alt+h/j/k/l 选窗口 · Enter 直达 · Alt+q 关窗 · Alt+k/↑ 返回应用 · Space 返回桌面" pageHint
    }

    UpdateHintBarText() {
        if IsObject(this.HintText)
            try this.HintText.Text := this.GetHintBarText()
    }

    PositionAndShowDesktopStrip(withFadeIn := false, noActivate := false) {
        workW := this.WorkArea.Right - this.WorkArea.Left
        workH := this.WorkArea.Bottom - this.WorkArea.Top
        physMainW := Round(this.MainWidth * this.DpiScale)
        this.MainX := this.WorkArea.Left + Floor((workW - physMainW) / 2)
        ; 靠上居中定位，为第 2 层 Alt+Tab 图标条和第 3 层按需窗口预览预留舒适空间。
        this.MainY := Max(
            this.WorkArea.Top + Round(24 * this.DpiScale),
            this.WorkArea.Top + Floor(workH * 0.16)
        )

        this.Window.Show(
            "x" this.MainX " y" this.MainY
                " w" this.MainWidth " h" this.MainHeight
                (noActivate ? " NoActivate" : "")
        )
        if withFadeIn {
            global GLOBAL_SWITCHER_ANIMATION_DURATION_MS
            StartWindowFadeIn(this.Window.Hwnd, Min(75, GLOBAL_SWITCHER_ANIMATION_DURATION_MS), this.Theme.IsDark)
        }
    }

    CreateDesktopOutline() {
        if IsObject(this.DesktopOutline)
            return
        this.DesktopOutline := CreateFluentOutlineWindow(this.Window.Hwnd)
        this.RenderDesktopOutline()
    }

    RenderDesktopOutline() {
        if !IsObject(this.DesktopOutline)
            return
        isPrimary := (this.FocusLayer = "desktops")
        RenderFluentOutline(
            this.DesktopOutline.Hwnd,
            this.CardWidth,
            this.CardHeight,
            this.Theme.Accent,
            isPrimary ? 2.2 : 1.5,
            10,
            isPrimary ? 0x16 : 0x08,
            isPrimary ? 0xF0 : 0x6C,
            this.DpiScale
        )
    }

    UpdateDesktopSelection() {
        if this.Closed || !IsObject(this.DesktopOutline)
            return
        visibleIdx := this.SelectedDesktopIndex - this.DesktopVisibleStart + 1
        if visibleIdx < 1 || visibleIdx > this.DesktopCards.Length
            return
        card := this.DesktopCards[visibleIdx]
        try WinGetClientPos(&clientX, &clientY, &clientW, &clientH, "ahk_id " this.Window.Hwnd)
        catch
            return

        this.RenderDesktopOutline()
        this.MoveOutlineAnimated(
            this.DesktopAnimation,
            this.DesktopOutline,
            clientX + Round(card.X * this.DpiScale),
            clientY + Round(card.Y * this.DpiScale),
            card.Width,
            card.Height,
            false
        )
    }

    ; =========================================================================
    ; 第 2 层：Alt+Tab 同款大图标条（始终显示，随第 1 层桌面实时切换）
    ; =========================================================================
    BuildAndShowAppBar(withFadeIn := false) {
        global GLOBAL_SWITCHER_VISIBLE_APP_COUNT
        if this.Closed
            return

        previousCritical := A_IsCritical
        Critical
        try {
            desktop := this.GetSelectedDesktop()
            apps := desktop.Apps
            appCount := apps.Length

            createdBar := false
            if !IsObject(this.AppBarGui) {
                createdBar := true
                this.AppBarGui := Gui(
                    "+AlwaysOnTop -Caption +ToolWindow +E0x08000000 +Owner" this.Window.Hwnd,
                    "桌面应用图标条"
                )
                this.AppBarGui.BackColor := GetWindowSwitcherBackColor(this.Theme)
                this.AppBarGui.MarginX := 0
                this.AppBarGui.MarginY := 0
                ApplyWindowSwitcherBackdrop(this.AppBarGui.Hwnd, this.Theme.IsDark)

                this.AppEmptyLabel := this.AppBarGui.AddText(
                    "x0 y0 w1 h34 Hidden Center 0x200 Background" this.Theme.Footer
                )
                this.AppEmptyLabel.SetFont("s9 c" this.Theme.PlaceholderText, "Segoe UI Variable Text")
            }

            if appCount = 0 {
                this.AppVisibleCount := 0
                this.HasPrevApps := false
                this.HasNextApps := false
                this.AppBarWidth := Max(340, Min(this.MainWidth, 480))
                this.AppBarHeight := 58

                for slot in this.AppSlots {
                    slot.Picture.Visible := false
                    slot.Fallback.Visible := false
                    slot.Badge.Visible := false
                }
                if IsObject(this.LeftAppOverflow)
                    this.LeftAppOverflow.Visible := false
                if IsObject(this.RightAppOverflow)
                    this.RightAppOverflow.Visible := false

                this.AppEmptyLabel.Move(12, 12, this.AppBarWidth - 24, 34)
                this.AppEmptyLabel.Text := "桌面 " desktop.Num " 暂无应用 · 按 m 将当前窗口移入"
                SetRoundedControl(this.AppEmptyLabel.Hwnd, 8)
                this.AppEmptyLabel.Visible := true
            } else {
                this.AppEmptyLabel.Visible := false
                this.SelectedAppIndex := Min(Max(1, this.SelectedAppIndex), appCount)
                configuredMax := Max(1, Round(GLOBAL_SWITCHER_VISIBLE_APP_COUNT))
                workLogicalW := Floor((this.WorkArea.Right - this.WorkArea.Left) / this.DpiScale) - 48
                fitMax := Max(1, Floor((workLogicalW - this.AppBarPadding * 2 - this.AppOverflowWidth * 2) / this.AppItemWidth))
                maxVisible := Min(configuredMax, fitMax)
                this.AppVisibleCount := Min(appCount, maxVisible)

                if this.SelectedAppIndex < this.AppVisibleStart
                    this.AppVisibleStart := this.SelectedAppIndex
                else if this.SelectedAppIndex >= this.AppVisibleStart + this.AppVisibleCount
                    this.AppVisibleStart := this.SelectedAppIndex - this.AppVisibleCount + 1
                this.AppVisibleStart := Max(1, Min(this.AppVisibleStart, appCount - this.AppVisibleCount + 1))

                this.HasPrevApps := this.AppVisibleStart > 1
                this.HasNextApps := this.AppVisibleStart + this.AppVisibleCount - 1 < appCount
                this.AppIconAreaOffset := this.HasPrevApps ? this.AppOverflowWidth : 0

                this.AppBarWidth := this.AppBarPadding * 2
                    + this.AppVisibleCount * this.AppItemWidth
                    + (this.HasPrevApps ? this.AppOverflowWidth : 0)
                    + (this.HasNextApps ? this.AppOverflowWidth : 0)
                this.AppBarHeight := this.AppBarPadding * 2 + this.AppItemHeight

                ; 左右翻页箭头
                pillW := 26
                pillH := 44
                pillY := this.AppBarPadding + 1 + Floor((68 - pillH) / 2)
                leftX := this.AppBarPadding + Floor((this.AppOverflowWidth - pillW) / 2)
                rightX := this.AppBarPadding + this.AppIconAreaOffset
                    + this.AppVisibleCount * this.AppItemWidth
                    + Floor((this.AppOverflowWidth - pillW) / 2)

                if !IsObject(this.LeftAppOverflow) {
                    lIcon := CreateFluentChevronIcon(-1, pillW, pillH, this.Theme.IsDark, this.DpiScale)
                    if lIcon {
                        this.OwnedIcons.Push(lIcon)
                        this.LeftAppOverflow := this.AppBarGui.AddPicture("x0 y0 w" pillW " h" pillH " Hidden BackgroundTrans", "HICON:*" lIcon)
                    } else {
                        this.LeftAppOverflow := this.AppBarGui.AddText("x0 y0 w" pillW " h" pillH " Hidden Center 0x200 BackgroundTrans", "‹")
                        this.LeftAppOverflow.SetFont("s18 c" this.Theme.Header, "Segoe UI Variable Text")
                    }
                    this.LeftAppOverflow.OnEvent("Click", ObjBindMethod(this, "MoveApp", -1))
                }
                if !IsObject(this.RightAppOverflow) {
                    rIcon := CreateFluentChevronIcon(1, pillW, pillH, this.Theme.IsDark, this.DpiScale)
                    if rIcon {
                        this.OwnedIcons.Push(rIcon)
                        this.RightAppOverflow := this.AppBarGui.AddPicture("x0 y0 w" pillW " h" pillH " Hidden BackgroundTrans", "HICON:*" rIcon)
                    } else {
                        this.RightAppOverflow := this.AppBarGui.AddText("x0 y0 w" pillW " h" pillH " Hidden Center 0x200 BackgroundTrans", "›")
                        this.RightAppOverflow.SetFont("s18 c" this.Theme.Header, "Segoe UI Variable Text")
                    }
                    this.RightAppOverflow.OnEvent("Click", ObjBindMethod(this, "MoveApp", 1))
                }
                this.LeftAppOverflow.Move(leftX, pillY)
                this.LeftAppOverflow.Visible := this.HasPrevApps
                this.RightAppOverflow.Move(rightX, pillY)
                this.RightAppOverflow.Visible := this.HasNextApps

                ; 应用图标槽位（与 GlobalAppSwitcher 同款 50×50 + 右下角窗口计数角标）
                Loop this.AppVisibleCount {
                    slotIdx := A_Index
                    appIdx := this.AppVisibleStart + slotIdx - 1
                    app := apps[appIdx]
                    x := this.AppBarPadding + this.AppIconAreaOffset + (slotIdx - 1) * this.AppItemWidth + 13
                    y := this.AppBarPadding + 10

                    if slotIdx > this.AppSlots.Length {
                        pic := this.AppBarGui.AddPicture("x0 y0 w" this.AppIconSize " h" this.AppIconSize " Hidden")
                        fb := this.AppBarGui.AddText("x0 y0 w" this.AppIconSize " h" this.AppIconSize " Hidden Center 0x200 Background" this.Theme.Index)
                        fb.SetFont("s18 Bold c" this.Theme.Header, "Segoe UI Variable Text")
                        badge := this.AppBarGui.AddText("x0 y0 w20 h18 Hidden Center 0x200 Background" this.Theme.Index)
                        badge.SetFont("s8 Bold c" this.Theme.Header, "Segoe UI Variable Text")
                        for ctrl in [pic, fb, badge] {
                            ctrl.OnEvent("Click", ObjBindMethod(this, "OnAppSlotClick", slotIdx))
                            ctrl.OnEvent("DoubleClick", ObjBindMethod(this, "OnAppSlotDoubleClick", slotIdx))
                        }
                        this.AppSlots.Push({Picture: pic, Fallback: fb, Badge: badge})
                    }

                    slot := this.AppSlots[slotIdx]
                    slot.Picture.Move(x, y, this.AppIconSize, this.AppIconSize)
                    slot.Fallback.Move(x, y, this.AppIconSize, this.AppIconSize)
                    handle := GlobalSwitcherGetIcon(
                        app.ProcessPath,
                        Max(32, Round(this.AppIconSize * this.DpiScale)),
                        app.SampleHwnd,
                        app.Key
                    )
                    if handle {
                        slot.Picture.Value := "HICON:*" handle
                        slot.Picture.Visible := true
                        slot.Fallback.Visible := false
                    } else {
                        slot.Fallback.Text := StrUpper(SubStr(app.Name, 1, 1))
                        SetRoundedControl(slot.Fallback.Hwnd, 8)
                        slot.Fallback.Visible := true
                        slot.Picture.Visible := false
                    }

                    slot.Badge.Move(x + 34, y + 32, 20, 18)
                    slot.Badge.Text := String(app.Windows.Length)
                    SetRoundedControl(slot.Badge.Hwnd, 5)
                    slot.Badge.Visible := app.Windows.Length > 1
                }

                for slotIdx, slot in this.AppSlots {
                    if slotIdx <= this.AppVisibleCount
                        continue
                    slot.Picture.Visible := false
                    slot.Fallback.Visible := false
                    slot.Badge.Visible := false
                }
            }

            physBarW := Round(this.AppBarWidth * this.DpiScale)
            this.AppBarX := this.WorkArea.Left + Floor((this.WorkArea.Right - this.WorkArea.Left - physBarW) / 2)
            this.AppBarY := this.MainY + Round((this.MainHeight + 10) * this.DpiScale)

            this.AppBarGui.Show(
                "x" this.AppBarX " y" this.AppBarY
                    " w" this.AppBarWidth " h" this.AppBarHeight " NoActivate"
            )
            if createdBar && withFadeIn {
                global GLOBAL_SWITCHER_ANIMATION_DURATION_MS
                StartWindowFadeIn(this.AppBarGui.Hwnd, Min(75, GLOBAL_SWITCHER_ANIMATION_DURATION_MS), this.Theme.IsDark)
            }

            this.UpdateAppSelection()
        } finally {
            Critical previousCritical
        }
    }

    UpdateAppSelection() {
        if this.Closed || this.FocusLayer = "desktops" || this.AppVisibleCount = 0 {
            this.HideAppOutline()
            return
        }
        if !IsObject(this.AppOutline)
            this.AppOutline := CreateFluentOutlineWindow(this.AppBarGui.Hwnd)

        visibleIdx := this.SelectedAppIndex - this.AppVisibleStart + 1
        if visibleIdx < 1 || visibleIdx > this.AppVisibleCount {
            this.HideAppOutline()
            return
        }

        try WinGetClientPos(&clientX, &clientY, &clientW, &clientH, "ahk_id " this.AppBarGui.Hwnd)
        catch
            return

        isPrimary := (this.FocusLayer = "apps")
        RenderFluentOutline(
            this.AppOutline.Hwnd,
            68,
            68,
            this.Theme.Accent,
            isPrimary ? 2.2 : 1.5,
            12,
            isPrimary ? 0x16 : 0x08,
            isPrimary ? 0xF0 : 0x70,
            this.DpiScale
        )
        logicalX := this.AppBarPadding + this.AppIconAreaOffset + (visibleIdx - 1) * this.AppItemWidth + 4
        logicalY := this.AppBarPadding + 1
        this.MoveOutlineAnimated(
            this.AppAnimation,
            this.AppOutline,
            clientX + Round(logicalX * this.DpiScale),
            clientY + Round(logicalY * this.DpiScale),
            68,
            68,
            false
        )
    }

    HideAppOutline() {
        this.ResetOutlineAnimation(this.AppAnimation)
        if IsObject(this.AppOutline)
            try this.AppOutline.Hide()
    }

    ; =========================================================================
    ; 第 3 层：按需展开的应用窗口预览区（按 Space 后才出现）
    ; =========================================================================
    ShowAppWindowPreviews(withFadeIn := false) {
        if this.Closed || !this.AppPreviewExpanded
            return

        desktop := this.GetSelectedDesktop()
        app := this.GetSelectedApp()
        if !IsObject(app) || app.Windows.Length = 0 {
            this.HideAppWindowPreviews()
            return
        }

        previousCritical := A_IsCritical
        Critical
        try {
            windows := app.Windows
            count := windows.Length
            this.SelectedWindowIndex := Min(Max(1, this.SelectedWindowIndex), count)
            pageSize := this.PreviewPageSize
            this.PreviewPageStart := Floor((this.SelectedWindowIndex - 1) / pageSize) * pageSize + 1
            maxDisplay := Min(pageSize, count - this.PreviewPageStart + 1)
            gap := 12
            cardWidth := maxDisplay = 1 ? 380 : 300
            cardHeight := 196
            padding := 12

            maxLogicalW := Floor((this.WorkArea.Right - this.WorkArea.Left) / this.DpiScale) - 48
            columns := Min(maxDisplay, Max(1, Floor((maxLogicalW - padding * 2 + gap) / (cardWidth + gap))))
            rows := Ceil(maxDisplay / columns)
            this.PreviewColumns := columns
            this.PreviewRows := rows

            previewWidth := columns * cardWidth + (columns - 1) * gap + padding * 2
            previewHeight := rows * cardHeight + (rows - 1) * gap + padding * 2

            createdPreview := false
            if !IsObject(this.PreviewGui) {
                createdPreview := true
                this.PreviewGui := Gui(
                    "+AlwaysOnTop -Caption +ToolWindow +E0x08000000 +Owner" this.Window.Hwnd,
                    "应用窗口预览"
                )
                this.PreviewGui.BackColor := GetWindowSwitcherBackColor(this.Theme)
                this.PreviewGui.MarginX := 0
                this.PreviewGui.MarginY := 0
                ApplyWindowSwitcherBackdrop(this.PreviewGui.Hwnd, this.Theme.IsDark)
            }

            oldThumbnails := Map()
            for slot in this.PreviewSlots {
                if slot.Thumbnail
                    oldThumbnails[slot.SourceHwnd] := slot.Thumbnail
                slot.Thumbnail := 0
            }
            this.PreviewCards := []

            Loop maxDisplay {
                idx := A_Index
                win := windows[this.PreviewPageStart + idx - 1]
                if idx > this.PreviewSlots.Length {
                    placeholder := this.PreviewGui.AddText("x0 y0 w1 h1 Background" this.Theme.Preview)
                    bigIcon := this.PreviewGui.AddPicture("x0 y0 w44 h44 BackgroundTrans")
                    subLabel := this.PreviewGui.AddText("x0 y0 w1 h20 Center 0x200 0x4000 Background" this.Theme.Preview)
                    subLabel.SetFont("s8.5 c" this.Theme.PlaceholderText, "Segoe UI Variable Text")
                    hit := this.PreviewGui.AddText("x0 y0 w1 h1 BackgroundTrans", "")
                    footer := this.PreviewGui.AddText("x0 y0 w1 h1 Background" this.Theme.Footer)
                    title := this.PreviewGui.AddText("x0 y0 w1 h1 0x200 0x4000 Background" this.Theme.Footer)
                    title.SetFont("s9 c" this.Theme.Title, "Segoe UI Variable Text")
                    for ctrl in [placeholder, bigIcon, subLabel, hit, footer, title]
                        ctrl.OnEvent("Click", ObjBindMethod(this, "OnPreviewWindowClick", idx))
                    this.PreviewSlots.Push({
                        Placeholder: placeholder,
                        BigIcon: bigIcon,
                        SubLabel: subLabel,
                        Hit: hit,
                        Footer: footer,
                        Title: title,
                        Thumbnail: 0,
                        SourceHwnd: 0
                    })
                }

                slot := this.PreviewSlots[idx]
                cx := padding + Mod(idx - 1, columns) * (cardWidth + gap)
                cy := padding + Floor((idx - 1) / columns) * (cardHeight + gap)
                innerH := cardHeight - 40

                slot.X := cx
                slot.Y := cy
                slot.Width := cardWidth
                slot.Height := cardHeight
                slot.PreviewX := cx + 4
                slot.PreviewY := cy + 4
                slot.PreviewWidth := cardWidth - 8
                slot.PreviewHeight := innerH - 8
                slot.SourceHwnd := win.Hwnd
                slot.Window := win

                slot.Placeholder.Move(cx + 3, cy + 3, cardWidth - 6, innerH - 6)
                SetRoundedControl(slot.Placeholder.Hwnd, 10)
                slot.Hit.Move(cx + 3, cy + 3, cardWidth - 6, innerH - 6)
                slot.Footer.Move(cx + 3, cy + innerH, cardWidth - 6, 36)
                SetRoundedControl(slot.Footer.Hwnd, 10)
                slot.Title.Move(cx + 12, cy + innerH + 2, cardWidth - 24, 32)
                slot.Title.Text := win.Title

                canLiveThumb := !win.IsMinimized
                if canLiveThumb {
                    slot.BigIcon.Visible := false
                    slot.SubLabel.Visible := false
                    if oldThumbnails.Has(win.Hwnd) {
                        thumb := oldThumbnails[win.Hwnd]
                        oldThumbnails.Delete(win.Hwnd)
                        if UpdateDwmThumbnail(thumb, this.PreviewGui.Hwnd, slot.PreviewX, slot.PreviewY, slot.PreviewWidth, slot.PreviewHeight)
                            slot.Thumbnail := thumb
                        else
                            UnregisterDwmThumbnail(thumb)
                    }
                } else {
                    this.ShowPreviewSlotFallback(slot, win, desktop.Num, cx, cy, cardWidth, innerH)
                }

                slot.Placeholder.Visible := true
                slot.Hit.Visible := true
                slot.Footer.Visible := true
                slot.Title.Visible := true
                this.PreviewCards.Push(slot)
            }

            for , thumb in oldThumbnails
                UnregisterDwmThumbnail(thumb)

            for idx, slot in this.PreviewSlots {
                if idx <= maxDisplay
                    continue
                slot.Placeholder.Visible := false
                slot.BigIcon.Visible := false
                slot.SubLabel.Visible := false
                slot.Hit.Visible := false
                slot.Footer.Visible := false
                slot.Title.Visible := false
                slot.SourceHwnd := 0
            }

            physPreviewW := Round(previewWidth * this.DpiScale)
            physPreviewH := Round(previewHeight * this.DpiScale)
            previewX := this.WorkArea.Left + Floor((this.WorkArea.Right - this.WorkArea.Left - physPreviewW) / 2)
            previewY := this.AppBarY + Round((this.AppBarHeight + 10) * this.DpiScale)
            if previewY + physPreviewH > this.WorkArea.Bottom - 12
                previewY := Max(this.WorkArea.Top + 12, this.WorkArea.Bottom - physPreviewH - 12)

            this.PreviewGui.Show(
                "x" previewX " y" previewY
                    " w" previewWidth " h" previewHeight " NoActivate"
            )
            if createdPreview && withFadeIn {
                global GLOBAL_SWITCHER_ANIMATION_DURATION_MS
                StartWindowFadeIn(this.PreviewGui.Hwnd, Min(75, GLOBAL_SWITCHER_ANIMATION_DURATION_MS), this.Theme.IsDark)
            }

            ; Windows 11 支持对非当前虚拟桌面的非最小化窗口注册实时 DWM 缩略图；
            ; 若个别窗口注册失败，则自动回退到应用图标占位卡。
            this.Thumbnails := []
            for slot in this.PreviewCards {
                if !slot.Thumbnail && !slot.Window.IsMinimized {
                    slot.Thumbnail := RegisterDwmThumbnail(
                        this.PreviewGui.Hwnd,
                        slot.SourceHwnd,
                        slot.PreviewX,
                        slot.PreviewY,
                        slot.PreviewWidth,
                        slot.PreviewHeight
                    )
                    if !slot.Thumbnail {
                        this.ShowPreviewSlotFallback(
                            slot,
                            slot.Window,
                            desktop.Num,
                            slot.X,
                            slot.Y,
                            slot.Width,
                            slot.Height - 40
                        )
                    }
                }
                if slot.Thumbnail
                    this.Thumbnails.Push(slot.Thumbnail)
            }

            this.SelectedWindowIndex := Min(Max(1, this.SelectedWindowIndex), count)
            this.UpdatePreviewSelection()
            this.UpdateHintBarText()
        } finally {
            Critical previousCritical
        }
    }

    ShowPreviewSlotFallback(slot, win, desktopNum, cx, cy, cardWidth, innerH) {
        bigIconHandle := GlobalSwitcherGetIcon(
            win.ProcessPath,
            Max(32, Round(44 * this.DpiScale)),
            win.Hwnd,
            win.AppKey
        )
        if bigIconHandle {
            slot.BigIcon.Move(
                cx + Floor((cardWidth - 44) / 2),
                cy + Floor((innerH - 66) / 2),
                44,
                44
            )
            slot.BigIcon.Value := "HICON:*" bigIconHandle
            slot.BigIcon.Visible := true
        } else {
            slot.BigIcon.Visible := false
        }
        slot.SubLabel.Move(cx + 12, cy + Floor((innerH - 66) / 2) + 48, cardWidth - 24, 18)
        slot.SubLabel.Text := win.IsMinimized
            ? (win.AppName " · 窗口已最小化")
            : (win.AppName " · 位于桌面 " desktopNum)
        slot.SubLabel.Visible := true
    }

    HideAppWindowPreviews() {
        this.HidePreviewOutline()
        for slot in this.PreviewSlots {
            if slot.Thumbnail {
                UnregisterDwmThumbnail(slot.Thumbnail)
                slot.Thumbnail := 0
            }
        }
        this.Thumbnails := []
        this.PreviewCards := []
        if IsObject(this.PreviewGui)
            try this.PreviewGui.Hide()
    }

    HidePreviewOutline() {
        this.ResetOutlineAnimation(this.PreviewAnimation)
        if IsObject(this.PreviewOutline)
            try this.PreviewOutline.Hide()
    }

    UpdatePreviewSelection() {
        if this.Closed || !this.AppPreviewExpanded || this.PreviewCards.Length = 0 {
            this.HidePreviewOutline()
            return
        }
        if !IsObject(this.PreviewOutline)
            this.PreviewOutline := CreateFluentOutlineWindow(this.PreviewGui.Hwnd)

        app := this.GetSelectedApp()
        totalWindows := IsObject(app) ? app.Windows.Length : this.PreviewCards.Length
        this.SelectedWindowIndex := Min(Max(1, this.SelectedWindowIndex), totalWindows)
        slotIdx := this.SelectedWindowIndex - this.PreviewPageStart + 1
        if slotIdx < 1 || slotIdx > this.PreviewCards.Length {
            this.ResetOutlineAnimation(this.PreviewAnimation)
            this.ShowAppWindowPreviews(false)
            return
        }
        card := this.PreviewCards[slotIdx]
        try WinGetClientPos(&clientX, &clientY, &clientW, &clientH, "ahk_id " this.PreviewGui.Hwnd)
        catch
            return

        isPrimary := (this.FocusLayer = "windows")
        RenderFluentOutline(
            this.PreviewOutline.Hwnd,
            card.Width,
            card.Height,
            this.Theme.Accent,
            isPrimary ? 2.2 : 1.6,
            10,
            isPrimary ? 0x14 : 0x06,
            isPrimary ? 0xF0 : 0x88,
            this.DpiScale
        )
        this.MoveOutlineAnimated(
            this.PreviewAnimation,
            this.PreviewOutline,
            clientX + Round(card.X * this.DpiScale),
            clientY + Round(card.Y * this.DpiScale),
            card.Width,
            card.Height,
            false
        )
    }

    ; =========================================================================
    ; 通用选框缓动引擎
    ; =========================================================================
    MoveOutlineAnimated(animation, outline, targetX, targetY, width, height, renderIfSized := true) {
        global GLOBAL_SWITCHER_ANIMATION_DURATION_MS
        duration := Max(0, Round(GLOBAL_SWITCHER_ANIMATION_DURATION_MS))
        if !animation.Initialized || duration = 0 {
            animation.Initialized := true
            animation.Active := false
            animation.CurrentX := targetX
            animation.CurrentY := targetY
            animation.TargetX := targetX
            animation.TargetY := targetY
            animation.Outline := outline
            animation.Width := width
            animation.Height := height
            SetTimer animation.Timer, 0
            PositionFluentOutline(outline.Hwnd, targetX, targetY, true)
            return
        }

        if animation.TargetX = targetX && animation.TargetY = targetY {
            if !animation.Active
                PositionFluentOutline(outline.Hwnd, targetX, targetY, true)
            return
        }

        animation.Outline := outline
        animation.FromX := animation.CurrentX
        animation.FromY := animation.CurrentY
        animation.TargetX := targetX
        animation.TargetY := targetY
        animation.StartTime := A_TickCount
        animation.Duration := duration
        animation.Active := true
        SetTimer animation.Timer, 10
    }

    AnimateOutline(animation) {
        if this.Closed || !animation.Active || !IsObject(animation.Outline) {
            SetTimer animation.Timer, 0
            return
        }
        progress := Min(1, (A_TickCount - animation.StartTime) / animation.Duration)
        inverse := 1 - progress
        eased := 1 - inverse * inverse * inverse
        animation.CurrentX := animation.FromX + (animation.TargetX - animation.FromX) * eased
        animation.CurrentY := animation.FromY + (animation.TargetY - animation.FromY) * eased
        try DllCall(
            "user32\SetWindowPos",
            "Ptr", animation.Outline.Hwnd,
            "Ptr", 0,
            "Int", Round(animation.CurrentX),
            "Int", Round(animation.CurrentY),
            "Int", 0,
            "Int", 0,
            "UInt", 0x15
        )
        if progress >= 1 {
            animation.Active := false
            SetTimer animation.Timer, 0
        }
    }

    ResetOutlineAnimation(animation) {
        animation.Active := false
        animation.Initialized := false
        if animation.HasOwnProp("Timer") && animation.Timer
            SetTimer animation.Timer, 0
    }

    ; =========================================================================
    ; 三层交互导航
    ; =========================================================================
    ToggleAppPreviewLayer() {
        if this.Closed
            return
        if this.FocusLayer = "desktops" {
            desktop := this.GetSelectedDesktop()
            if desktop.Apps.Length = 0
                return
            ; 若该桌面仅有一个应用且包含多个同类窗口，按 Space 直接聚焦第 3 层窗口，
            ; 方便立刻用 h/l 或方向键在同类窗口间左右切换。
            this.FocusLayer := (desktop.Apps.Length = 1 && desktop.Apps[1].Windows.Length > 1)
                ? "windows"
                : "apps"
            this.AppPreviewExpanded := true
            this.SelectedAppIndex := Min(Max(1, this.SelectedAppIndex), desktop.Apps.Length)
            this.SelectedWindowIndex := 1
            this.PreviewPageStart := 1
            this.UpdateDesktopSelection()
            if this.InitialMode = "strip"
                this.BuildAndShowAppBar(true)
            this.UpdateAppSelection()
            this.ResetOutlineAnimation(this.PreviewAnimation)
            this.ShowAppWindowPreviews(true)
            this.UpdateHintBarText()
            return
        }

        ; 再次按 Space：收起第 3 层，回到第 1 层桌面条（strip 模式同步收起第 2 层图标条）。
        this.FocusLayer := "desktops"
        this.AppPreviewExpanded := false
        this.HideAppOutline()
        this.HideAppWindowPreviews()
        if this.InitialMode = "strip"
            this.HideAppBar()
        this.UpdateDesktopSelection()
        this.UpdateHintBarText()
    }

    MoveHorizontal(delta) {
        if this.Closed
            return
        if this.FocusLayer = "desktops" {
            this.MoveDesktop(delta)
            return
        }
        if this.FocusLayer = "apps" {
            desktop := this.GetSelectedDesktop()
            if desktop.Apps.Length = 1 && this.PreviewCards.Length > 1 {
                this.FocusLayer := "windows"
                this.UpdateAppSelection()
                this.UpdateHintBarText()
            } else {
                this.MoveApp(delta)
                return
            }
        }
        if this.FocusLayer = "windows" {
            app := this.GetSelectedApp()
            totalWindows := IsObject(app) ? app.Windows.Length : 0
            if totalWindows = 0
                return
            nextIdx := this.SelectedWindowIndex + delta
            if nextIdx < 1
                nextIdx := totalWindows
            else if nextIdx > totalWindows
                nextIdx := 1
            this.SelectedWindowIndex := nextIdx
            this.UpdatePreviewSelection()
        }
    }

    MoveDesktop(delta, *) {
        if this.Closed || this.Desktops.Length = 0
            return
        nextIdx := this.SelectedDesktopIndex + delta
        if nextIdx < 1
            nextIdx := this.Desktops.Length
        else if nextIdx > this.Desktops.Length
            nextIdx := 1
        this.SelectedDesktopIndex := nextIdx
        this.SelectedAppIndex := 1
        this.AppVisibleStart := 1
        this.SelectedWindowIndex := 1

        oldStart := this.DesktopVisibleStart
        this.EnsureDesktopVisible()
        if this.DesktopVisibleStart != oldStart {
            this.BuildDesktopStrip()
            this.PositionAndShowDesktopStrip(false)
            this.ResetOutlineAnimation(this.DesktopAnimation)
        }
        this.UpdateDesktopSelection()
        this.ResetOutlineAnimation(this.AppAnimation)
        if this.ShouldShowAppBar()
            this.BuildAndShowAppBar(false)
        if this.AppPreviewExpanded {
            this.ResetOutlineAnimation(this.PreviewAnimation)
            this.ShowAppWindowPreviews(false)
        }
    }

    MoveApp(delta, *) {
        if this.Closed
            return
        desktop := this.GetSelectedDesktop()
        if desktop.Apps.Length = 0
            return
        if this.FocusLayer = "desktops" {
            this.FocusLayer := "apps"
            this.AppPreviewExpanded := true
        }
        nextIdx := this.SelectedAppIndex + delta
        if nextIdx < 1
            nextIdx := desktop.Apps.Length
        else if nextIdx > desktop.Apps.Length
            nextIdx := 1
        this.SelectedAppIndex := nextIdx
        this.SelectedWindowIndex := 1

        oldStart := this.AppVisibleStart
        this.BuildAndShowAppBar(false)
        if this.AppVisibleStart != oldStart
            this.ResetOutlineAnimation(this.AppAnimation)
        this.UpdateDesktopSelection()
        this.UpdateAppSelection()
        if this.AppPreviewExpanded {
            this.ResetOutlineAnimation(this.PreviewAnimation)
            this.ShowAppWindowPreviews(false)
        }
        this.UpdateHintBarText()
    }

    MoveVertical(delta) {
        if this.Closed
            return
        if delta > 0 {
            if this.FocusLayer = "desktops" {
                this.ToggleAppPreviewLayer()
                return
            }
            if this.FocusLayer = "apps" {
                app := this.GetSelectedApp()
                totalWindows := IsObject(app) ? app.Windows.Length : 0
                if totalWindows > 0 {
                    this.FocusLayer := "windows"
                    this.SelectedWindowIndex := Min(Max(1, this.SelectedWindowIndex), totalWindows)
                    this.UpdateAppSelection()
                    this.UpdatePreviewSelection()
                    this.UpdateHintBarText()
                }
                return
            }
            if this.FocusLayer = "windows" {
                app := this.GetSelectedApp()
                totalWindows := IsObject(app) ? app.Windows.Length : 0
                nextIdx := this.SelectedWindowIndex + this.PreviewColumns
                if nextIdx <= totalWindows {
                    this.SelectedWindowIndex := nextIdx
                    this.UpdatePreviewSelection()
                }
            }
            return
        }

        ; delta < 0 (Up / k)
        if this.FocusLayer = "windows" {
            prevIdx := this.SelectedWindowIndex - this.PreviewColumns
            if prevIdx >= 1 {
                this.SelectedWindowIndex := prevIdx
                this.UpdatePreviewSelection()
            } else {
                this.FocusLayer := "apps"
                this.UpdateAppSelection()
                this.UpdatePreviewSelection()
                this.UpdateHintBarText()
            }
            return
        }
        if this.FocusLayer = "apps" {
            this.FocusLayer := "desktops"
            this.AppPreviewExpanded := false
            this.HideAppOutline()
            this.HideAppWindowPreviews()
            if this.InitialMode = "strip"
                this.HideAppBar()
            this.UpdateDesktopSelection()
            this.UpdateHintBarText()
        }
    }

    MoveToBoundary(toEnd := false) {
        if this.Closed
            return
        if this.FocusLayer = "desktops" {
            this.SelectedDesktopIndex := toEnd ? this.Desktops.Length : 1
            this.SelectedAppIndex := 1
            this.AppVisibleStart := 1
            this.SelectedWindowIndex := 1
            this.EnsureDesktopVisible()
            this.BuildDesktopStrip()
            this.PositionAndShowDesktopStrip(false)
            this.ResetOutlineAnimation(this.DesktopAnimation)
            this.UpdateDesktopSelection()
            if this.ShouldShowAppBar()
                this.BuildAndShowAppBar(false)
            return
        }
        if this.FocusLayer = "apps" {
            desktop := this.GetSelectedDesktop()
            if desktop.Apps.Length = 0
                return
            this.SelectedAppIndex := toEnd ? desktop.Apps.Length : 1
            this.SelectedWindowIndex := 1
            this.BuildAndShowAppBar(false)
            this.ResetOutlineAnimation(this.AppAnimation)
            this.UpdateAppSelection()
            if this.AppPreviewExpanded
                this.ShowAppWindowPreviews(false)
            return
        }
        if this.FocusLayer = "windows" {
            app := this.GetSelectedApp()
            totalWindows := IsObject(app) ? app.Windows.Length : 0
            if totalWindows > 0 {
                this.SelectedWindowIndex := toEnd ? totalWindows : 1
                this.UpdatePreviewSelection()
            }
        }
    }

    SelectNumber(number) {
        if this.Closed || number < 1 || number > 9
            return
        if this.FocusLayer = "windows" {
            app := this.GetSelectedApp()
            if IsObject(app) && number <= app.Windows.Length {
                this.SelectedWindowIndex := number
                this.Commit()
            }
            return
        }
        if this.FocusLayer = "apps" {
            desktop := this.GetSelectedDesktop()
            if number <= desktop.Apps.Length {
                this.SelectedAppIndex := number
                this.SelectedWindowIndex := 1
                this.Commit()
            }
            return
        }
        if number <= this.Desktops.Length {
            this.SelectedDesktopIndex := number
            this.FocusLayer := "desktops"
            this.Commit()
        }
    }

    ; --- 鼠标点击回调 ---
    OnDesktopSlotClick(slotIndex, *) {
        desktopIndex := this.DesktopVisibleStart + slotIndex - 1
        if this.Closed || desktopIndex < 1 || desktopIndex > this.Desktops.Length
            return
        if desktopIndex = this.SelectedDesktopIndex {
            this.FocusLayer := "desktops"
            this.Commit()
            return
        }
        this.SelectedDesktopIndex := desktopIndex
        this.SelectedAppIndex := 1
        this.AppVisibleStart := 1
        this.SelectedWindowIndex := 1
        this.UpdateDesktopSelection()
        this.ResetOutlineAnimation(this.AppAnimation)
        if this.ShouldShowAppBar()
            this.BuildAndShowAppBar(false)
        if this.AppPreviewExpanded {
            this.ResetOutlineAnimation(this.PreviewAnimation)
            this.ShowAppWindowPreviews(false)
        }
    }

    OnDesktopSlotRightClick(slotIndex, *) {
        desktopIndex := this.DesktopVisibleStart + slotIndex - 1
        if this.Closed || desktopIndex < 1 || desktopIndex > this.Desktops.Length
            return
        this.SelectedDesktopIndex := desktopIndex
        this.MoveOriginWindow(false)
    }

    OnAppSlotClick(slotIndex, *) {
        appIndex := this.AppVisibleStart + slotIndex - 1
        desktop := this.GetSelectedDesktop()
        if this.Closed || appIndex < 1 || appIndex > desktop.Apps.Length
            return
        this.SelectedAppIndex := appIndex
        this.SelectedWindowIndex := 1
        this.FocusLayer := "apps"
        this.AppPreviewExpanded := true
        this.UpdateDesktopSelection()
        this.UpdateAppSelection()
        this.ResetOutlineAnimation(this.PreviewAnimation)
        this.ShowAppWindowPreviews(true)
        this.UpdateHintBarText()
    }

    OnAppSlotDoubleClick(slotIndex, *) {
        appIndex := this.AppVisibleStart + slotIndex - 1
        desktop := this.GetSelectedDesktop()
        if this.Closed || appIndex < 1 || appIndex > desktop.Apps.Length
            return
        this.SelectedAppIndex := appIndex
        this.SelectedWindowIndex := 1
        this.FocusLayer := "apps"
        this.Commit()
    }

    OnPreviewWindowClick(cardIndex, *) {
        if this.Closed || cardIndex < 1 || cardIndex > this.PreviewCards.Length
            return
        this.FocusLayer := "windows"
        this.SelectedWindowIndex := this.PreviewPageStart + cardIndex - 1
        this.Commit()
    }

    ; --- 提交 / 取消 / 桌面管理 ---
    Commit(*) {
        if this.Closed
            return
        if this.FocusLayer = "apps" || this.FocusLayer = "windows" {
            app := this.GetSelectedApp()
            if IsObject(app) && app.Windows.Length > 0 {
                winIdx := Min(Max(1, this.SelectedWindowIndex), app.Windows.Length)
                win := app.Windows[winIdx]
                this.Close()
                ActivateWindowRecord(win)
                return
            }
        }

        targetNum := this.GetSelectedDesktop().Num
        this.Close()
        ; 等待面板销毁后的系统焦点回退完成，避免切向空桌面时被原桌面窗口抢回焦点；
        ; 若带激活的切换未到达目标（常见于空桌面），回退到不依赖前景窗口的直接切换。
        Sleep 35
        try VD.goToDesktopNum(targetNum)
        currentNum := 0
        try currentNum := VD.getCurrentDesktopNum()
        if currentNum != targetNum
            try VD.goToDesktopNum(targetNum, false)
        try ShowVirtualDesktopSwitchOsd(targetNum)
    }

    Cancel(*) {
        if this.Closed
            return
        origin := this.OriginHwnd
        this.Close()
        if origin && WinExist("ahk_id " origin)
            try WinActivate "ahk_id " origin
    }

    MoveOriginWindow(follow := false) {
        if this.Closed || !this.OriginHwnd || !DllCall("user32\IsWindow", "Ptr", this.OriginHwnd, "Int")
            return
        targetNum := this.GetSelectedDesktop().Num
        winTitle := "ahk_id " this.OriginHwnd
        prevDetectHidden := DetectHiddenWindows(true)
        try {
            if follow {
                this.Close()
                VD.MoveWindowToDesktopNum(winTitle, targetNum).follow()
                return
            }
            VD.MoveWindowToDesktopNum(winTitle, targetNum)
        } catch {
            return
        } finally {
            DetectHiddenWindows(prevDetectHidden)
        }
        this.RefreshSnapshot(targetNum)
    }

    TogglePinOriginWindow() {
        if this.Closed || !this.OriginHwnd || !DllCall("user32\IsWindow", "Ptr", this.OriginHwnd, "Int")
            return
        prevDetectHidden := DetectHiddenWindows(true)
        try {
            VD.TogglePinWindow("ahk_id " this.OriginHwnd)
        } finally {
            DetectHiddenWindows(prevDetectHidden)
        }
        this.RefreshSnapshot(this.SelectedDesktopIndex)
    }

    CreateNewDesktop(*) {
        if this.Closed
            return
        try VD.createDesktop(false)
        newCount := 1
        try newCount := VD.getCount()
        this.RefreshSnapshot(newCount)
    }

    ResolveLiveDesktopNum(targetDesktop, liveCount := 0) {
        if liveCount <= 0 {
            liveCount := 1
            try liveCount := Max(1, VD.getCount())
        }
        liveIds := GetVirtualDesktopIds()
        if targetDesktop.Id != "" && liveIds.Length = liveCount {
            for idx, desktopId in liveIds {
                if desktopId = targetDesktop.Id
                    return idx
            }
            return 0
        }
        if liveCount != this.Desktops.Length
            return 0
        return targetDesktop.Num >= 1 && targetDesktop.Num <= liveCount ? targetDesktop.Num : 0
    }

    RemoveSelectedDesktop() {
        if this.Closed || this.Desktops.Length <= 1
            return
        targetDesktop := this.GetSelectedDesktop()
        liveCount := 1
        try liveCount := Max(1, VD.getCount())
        if liveCount <= 1 {
            this.RefreshSnapshot(1)
            return
        }

        ; 删除前按虚拟桌面稳定 GUID 重新核对位置，防止后台删除或重排导致旧序号误删相邻桌面。
        resolvedNum := this.ResolveLiveDesktopNum(targetDesktop, liveCount)
        if resolvedNum = 0 {
            this.RefreshSnapshot(Min(targetDesktop.Num, liveCount))
            return
        }

        fallbackNum := resolvedNum > 1 ? resolvedNum - 1 : 2
        try VD.removeDesktop(resolvedNum, fallbackNum)
        this.RefreshSnapshot(Min(resolvedNum, liveCount - 1))
    }

    RenameSelectedDesktop() {
        if this.Closed || this.ModalOpen
            return
        desktop := this.GetSelectedDesktop()
        this.ModalOpen := true
        resolvedNum := desktop.Num
        try {
            result := InputBox(
                "输入桌面 " desktop.Num " 的新名称（留空恢复默认名称）：",
                "重命名虚拟桌面",
                "w340 h125",
                desktop.Name
            )
            if result.Result = "OK" {
                liveCount := 1
                try liveCount := Max(1, VD.getCount())
                resolvedNum := this.ResolveLiveDesktopNum(desktop, liveCount)
                if resolvedNum > 0 {
                    try VD.setNameToDesktopNum(Trim(result.Value), resolvedNum)
                } else {
                    resolvedNum := Min(desktop.Num, liveCount)
                }
            }
        } finally {
            this.ModalOpen := false
            this.FocusCheckReadyAt := A_TickCount + 200
        }
        if !this.Closed {
            try WinActivate "ahk_id " this.Window.Hwnd
            this.RefreshSnapshot(resolvedNum)
        }
    }

    TrackPendingClose(hwnd, mode, keepIndex) {
        if this.Closed || !hwnd
            return
        this.PendingCloses[hwnd] := {
            StartedAt: A_TickCount,
            Mode: mode,
            KeepIndex: keepIndex
        }
        this.WatchPendingCloses()
        if this.PendingCloses.Count && this.CloseWatcher
            SetTimer this.CloseWatcher, 50
    }

    WatchPendingCloses() {
        if this.Closed {
            if this.CloseWatcher
                SetTimer this.CloseWatcher, 0
            return
        }
        if !this.PendingCloses.Count {
            if this.CloseWatcher
                SetTimer this.CloseWatcher, 0
            return
        }
        closedAny := false
        lastMode := ""
        lastKeepIndex := 1
        done := []
        for hwnd, info in this.PendingCloses {
            if !DllCall("user32\IsWindow", "Ptr", hwnd, "Int") {
                closedAny := true
                lastMode := info.Mode
                lastKeepIndex := info.KeepIndex
                done.Push(hwnd)
            } else if A_TickCount - info.StartedAt >= 3000 {
                done.Push(hwnd)
            }
        }
        for hwnd in done
            this.PendingCloses.Delete(hwnd)
        if !this.PendingCloses.Count && this.CloseWatcher
            SetTimer this.CloseWatcher, 0
        if !closedAny
            return
        if this.SearchMode || lastMode = "search"
            this.RefreshSearchSnapshot(lastKeepIndex)
        else
            this.RefreshSnapshot(lastKeepIndex)
    }

    CloseSelectedPreviewWindow() {
        if this.Closed || (this.FocusLayer != "apps" && this.FocusLayer != "windows")
            return
        app := this.GetSelectedApp()
        if !IsObject(app) || app.Windows.Length = 0
            return
        idx := Min(Max(1, this.SelectedWindowIndex), app.Windows.Length)
        win := app.Windows[idx]
        if !DllCall("user32\PostMessageW", "Ptr", win.Hwnd, "UInt", 0x10, "Ptr", 0, "Ptr", 0, "Int")
            return
        this.TrackPendingClose(win.Hwnd, "preview", this.SelectedDesktopIndex)
    }

    RefreshSnapshot(keepDesktopIndex := 0) {
        if this.Closed
            return
        this.RefreshTimer := 0
        this.Snapshot := GetVirtualDesktopSnapshot(this.OriginHwnd)
        this.Monitors := this.Snapshot.Monitors
        this.Desktops := this.Snapshot.Desktops
        target := keepDesktopIndex > 0 ? keepDesktopIndex : this.SelectedDesktopIndex
        this.SelectedDesktopIndex := Min(Max(1, target), this.Desktops.Length)
        desktop := this.GetSelectedDesktop()
        if desktop.Apps.Length = 0 {
            this.FocusLayer := "desktops"
            this.AppPreviewExpanded := false
            this.SelectedAppIndex := 1
            this.SelectedWindowIndex := 1
            this.PreviewPageStart := 1
        } else {
            this.SelectedAppIndex := Min(Max(1, this.SelectedAppIndex), desktop.Apps.Length)
        }

        this.EnsureDesktopVisible()
        this.BuildDesktopStrip()
        this.PositionAndShowDesktopStrip(false)
        this.ResetOutlineAnimation(this.DesktopAnimation)
        this.UpdateDesktopSelection()
        this.ResetOutlineAnimation(this.AppAnimation)
        if this.ShouldShowAppBar()
            this.BuildAndShowAppBar(false)
        else
            this.HideAppBar()
        if this.AppPreviewExpanded {
            this.ResetOutlineAnimation(this.PreviewAnimation)
            this.ShowAppWindowPreviews(false)
        } else {
            this.HideAppWindowPreviews()
        }
        this.UpdateHintBarText()
    }

    WatchFocus() {
        if this.Closed {
            if this.FocusWatcher
                SetTimer this.FocusWatcher, 0
            return
        }
        if this.ModalOpen || A_TickCount < this.FocusCheckReadyAt
            return
        active := WinExist("A")
        ; 失焦时仅关闭面板，不抢回用户刚刚切换过去的目标窗口或新打开的选择器。
        if !this.IsOwnedWindow(active)
            this.Close()
    }

    IsOwnedWindow(hwnd) {
        if !hwnd
            return false
        for win in [this.Window, this.SearchGui, this.AppBarGui, this.PreviewGui, this.DesktopOutline, this.AppOutline, this.PreviewOutline] {
            if IsObject(win) && hwnd = win.Hwnd
                return true
        }
        return false
    }

    EnterSearchMode(initialText := "") {
        if this.Closed || this.ModalOpen
            return
        this.SearchMode := true
        this.HideAppWindowPreviews()
        this.HideAppBar()
        this.UpdateHintBarText()
        this.EnsureSearchGui()
        if initialText != "" {
            this.SearchQuery := initialText
            this.SearchEdit.Value := initialText
        }
        this.ApplySearchFilter()
        try WinActivate "ahk_id " this.SearchGui.Hwnd
        try this.SearchEdit.Focus()
        if initialText != "" {
            len := StrLen(initialText)
            try SendMessage(0x00B1, len, len, this.SearchEdit.Hwnd) ; EM_SETSEL 光标置末
        } else {
            this.SelectAllSearchText()
        }
    }

    SelectAllSearchText() {
        if IsObject(this.SearchEdit)
            try SendMessage(0x00B1, 0, -1, this.SearchEdit.Hwnd) ; EM_SETSEL
    }

    EnsureSearchGui() {
        if IsObject(this.SearchGui)
            return

        searchWidth := 940
        leftPaneWidth := 548
        rightPaneX := 566
        rightPaneWidth := searchWidth - rightPaneX - 14 ; 360
        rowHeight := 52
        headerHeight := 60
        this.SearchGui := Gui(
            "+AlwaysOnTop -Caption +ToolWindow +Owner" this.Window.Hwnd,
            "跨桌面搜索窗口"
        )
        this.SearchGui.BackColor := GetWindowSwitcherBackColor(this.Theme)
        this.SearchGui.MarginX := 0
        this.SearchGui.MarginY := 0
        ApplyWindowSwitcherBackdrop(this.SearchGui.Hwnd, this.Theme.IsDark)

        ; 顶部 Command Palette 一体式搜索胶囊（内嵌 GDI+ 放大镜 + 无框大号输入 + 计数胶囊 + 焦点光条）
        pillBgColor := this.Theme.IsDark ? "14171D" : "FFFFFF"
        pillBorderColor := this.Theme.IsDark ? "2A303B" : "D6DCE5"
        badgeBgColor := this.Theme.IsDark ? "232832" : "EEF2F7"
        dividerColor := this.Theme.IsDark ? "2C323C" : "DDE2EA"

        pillBorder := this.SearchGui.AddText(
            "x13 y11 w" (searchWidth - 26) " h40 Disabled Background" pillBorderColor
        )
        SetRoundedControl(pillBorder.Hwnd, 11)

        pillBg := this.SearchGui.AddText(
            "x14 y12 w" (searchWidth - 28) " h38 Disabled Background" pillBgColor
        )
        SetRoundedControl(pillBg.Hwnd, 10)

        focusBar := this.SearchGui.AddText(
            "x24 y49 w" (searchWidth - 48) " h2 Disabled Background" this.Theme.Accent
        )
        SetRoundedControl(focusBar.Hwnd, 1)

        this.SearchIconHandle := CreateFluentSearchIcon(18, this.Theme.Accent, this.DpiScale)
        if this.SearchIconHandle {
            this.SearchGui.AddPicture(
                "x26 y22 w18 h18 BackgroundTrans",
                "HICON:*" this.SearchIconHandle
            )
        } else {
            prefix := this.SearchGui.AddText(
                "x24 y19 w22 h24 Center 0x200 BackgroundTrans",
                "/"
            )
            prefix.SetFont("s12 Bold c" this.Theme.Accent, "Segoe UI Variable Text")
        }

        this.SearchEdit := this.SearchGui.AddEdit(
            "x52 y20 w" (searchWidth - 166) " h24 -E0x200 Background" pillBgColor " c" this.Theme.Title,
            this.SearchQuery
        )
        this.SearchEdit.SetFont("s11.5 Norm", "Segoe UI Variable Text")
        placeholder := "跨桌面搜索应用、窗口标题、桌面名或拼音首字母…"
        try SendMessage(0x1501, 1, StrPtr(placeholder), this.SearchEdit.Hwnd) ; EM_SETCUEBANNER
        this.SearchEdit.OnEvent("Change", ObjBindMethod(this, "OnSearchEditChange"))

        this.SearchCountText := this.SearchGui.AddText(
            "x" (searchWidth - 106) " y20 w82 h22 Center 0x200 Background" badgeBgColor,
            ""
        )
        this.SearchCountText.SetFont("s8.5 Bold c" this.Theme.Secondary, "Segoe UI Variable Text")
        SetRoundedControl(this.SearchCountText.Hwnd, 11)

        this.SearchGui.AddText("x14 y59 w" (searchWidth - 28) " h1 Disabled Background" dividerColor)

        this.SearchEmptyLabel := this.SearchGui.AddText(
            "x14 y" (headerHeight + 12) " w" (searchWidth - 28) " h42 Hidden Center 0x200 BackgroundTrans",
            "没有匹配的跨桌面窗口"
        )
        this.SearchEmptyLabel.SetFont("s10 c" this.Theme.PlaceholderText, "Segoe UI Variable Text")

        selectedRowBg := this.Theme.IsDark ? "242B36" : "E6EFFA"

        Loop this.SearchMaxVisibleRows {
            rowIndex := A_Index
            y := headerHeight + 8 + (rowIndex - 1) * rowHeight
            ; 未选中行不显示底块，保持毛玻璃通透感；仅选中行呈现柔和圆角高亮卡片。
            bg := this.SearchGui.AddText(
                "x14 y" y " w" (leftPaneWidth - 14) " h" (rowHeight - 6) " Hidden Background" selectedRowBg
            )
            SetRoundedControl(bg.Hwnd, 9)
            accentBar := this.SearchGui.AddText(
                "x16 y" (y + 10) " w3 h" (rowHeight - 26) " Hidden Background" this.Theme.Accent
            )
            SetRoundedControl(accentBar.Hwnd, 2)
            iconPic := this.SearchGui.AddPicture(
                "x28 y" (y + 8) " w30 h30 Hidden"
            )
            fallback := this.SearchGui.AddText(
                "x28 y" (y + 8) " w30 h30 Hidden Center 0x200 Background" this.Theme.Preview
            )
            fallback.SetFont("s11 Bold c" this.Theme.Header, "Segoe UI Variable Text")
            SetRoundedControl(fallback.Hwnd, 7)

            titleText := this.SearchGui.AddText(
                "x70 y" (y + 5) " w362 h20 Hidden 0x4000 BackgroundTrans",
                ""
            )
            titleText.SetFont("s10 Bold c" this.Theme.Title, "Segoe UI Variable Text")

            subText := this.SearchGui.AddText(
                "x70 y" (y + 26) " w362 h16 Hidden 0x4000 BackgroundTrans",
                ""
            )
            subText.SetFont("s8.5 Norm c" this.Theme.Secondary, "Segoe UI Variable Text")

            badgeText := this.SearchGui.AddText(
                "x442 y" (y + 12) " w94 h22 Hidden Center 0x200 0x4000 Background" badgeBgColor,
                ""
            )
            badgeText.SetFont("s8 Bold c" this.Theme.Header, "Segoe UI Variable Text")
            SetRoundedControl(badgeText.Hwnd, 11)

            ; 覆盖整行的透明点击热区，确保点击未选中行的空白处也能直接跳转。
            hit := this.SearchGui.AddText(
                "x14 y" y " w" (leftPaneWidth - 14) " h" (rowHeight - 6) " Hidden BackgroundTrans",
                ""
            )
            for ctrl in [hit, bg, accentBar, iconPic, fallback, titleText, subText, badgeText]
                ctrl.OnEvent("Click", ObjBindMethod(this, "OnSearchRowClick", rowIndex))

            this.SearchRowSlots.Push({
                Hit: hit,
                Bg: bg,
                AccentBar: accentBar,
                Icon: iconPic,
                Fallback: fallback,
                Title: titleText,
                Sub: subText,
                Badge: badgeText,
                IconKey: "",
                HasIcon: false
            })
        }

        ; 右侧实时 DWM 窗口缩略图预览区（Spotlight / Raycast 分栏风格）
        this.SearchPreviewDivider := this.SearchGui.AddText(
            "x" (rightPaneX - 9) " y" (headerHeight + 10) " w1 h260 Hidden Disabled Background" dividerColor
        )
        previewCardBg := this.Theme.IsDark ? "14171D" : "E9EEF5"
        this.SearchPreviewCard := this.SearchGui.AddText(
            "x" rightPaneX " y" (headerHeight + 12) " w" rightPaneWidth " h218 Hidden Background" previewCardBg
        )
        SetRoundedControl(this.SearchPreviewCard.Hwnd, 10)
        this.SearchPreviewCard.OnEvent("Click", (*) => this.CommitSearchSelection())

        this.SearchPreviewIcon := this.SearchGui.AddPicture(
            "x" (rightPaneX + Floor((rightPaneWidth - 48) / 2)) " y" (headerHeight + 76) " w48 h48 Hidden BackgroundTrans"
        )
        this.SearchPreviewFallbackText := this.SearchGui.AddText(
            "x" (rightPaneX + 16) " y" (headerHeight + 134) " w" (rightPaneWidth - 32) " h24 Hidden Center 0x200 BackgroundTrans",
            ""
        )
        this.SearchPreviewFallbackText.SetFont("s9 Norm c" this.Theme.Secondary, "Segoe UI Variable Text")

        this.SearchPreviewTitle := this.SearchGui.AddText(
            "x" (rightPaneX + 4) " y" (headerHeight + 240) " w" (rightPaneWidth - 8) " h22 Hidden 0x4000 BackgroundTrans",
            ""
        )
        this.SearchPreviewTitle.SetFont("s9.5 Bold c" this.Theme.Title, "Segoe UI Variable Text")

        this.SearchPreviewMeta := this.SearchGui.AddText(
            "x" (rightPaneX + 4) " y" (headerHeight + 263) " w" (rightPaneWidth - 8) " h18 Hidden 0x4000 BackgroundTrans",
            ""
        )
        this.SearchPreviewMeta.SetFont("s8.5 Norm c" this.Theme.Secondary, "Segoe UI Variable Text")

        this.SearchFooterDivider := this.SearchGui.AddText(
            "x14 y0 w" (searchWidth - 28) " h1 Hidden Disabled Background" dividerColor
        )
        this.SearchFooterBar := this.SearchGui.AddText(
            "x18 y0 w" (searchWidth - 36) " h24 Hidden Center 0x200 BackgroundTrans",
            "Alt+j/k 或 ↑/↓ 选择   ·   Enter 跨桌面直达   ·   Alt+q 关闭窗口   ·   Esc 关闭面板"
        )
        this.SearchFooterBar.SetFont("s8 Norm c" this.Theme.Hint, "Segoe UI Variable Text")
    }

    OnSearchEditChange(*) {
        if this.Closed || !this.SearchMode
            return
        SetTimer this.SearchDebounceTimer, -30
    }

    ApplySearchFilter() {
        if this.Closed || !this.SearchMode || !IsObject(this.SearchEdit)
            return
        query := Trim(this.SearchEdit.Value)
        this.SearchQuery := query
        this.SearchItems := SearchVirtualDesktopItems(this.Snapshot, query)
        this.SearchSelectedIndex := 1
        this.SearchScrollStart := 1
        this.RenderSearchResults()
        this.SyncDesktopHighlightToSearchSelection()
    }

    RenderSearchResults() {
        if !IsObject(this.SearchGui)
            return

        searchWidth := 940
        rightPaneX := 566
        rightPaneWidth := searchWidth - rightPaneX - 14 ; 360
        rowHeight := 52
        headerHeight := 60
        footerHeight := 30
        total := this.SearchItems.Length

        if IsObject(this.SearchCountText)
            this.SearchCountText.Text := total = 0 ? "无匹配" : total " 个窗口"

        visibleRows := Min(total, this.SearchMaxVisibleRows)
        if total > 0 {
            this.SearchSelectedIndex := Min(Max(1, this.SearchSelectedIndex), total)
            if this.SearchSelectedIndex < this.SearchScrollStart
                this.SearchScrollStart := this.SearchSelectedIndex
            else if this.SearchSelectedIndex >= this.SearchScrollStart + visibleRows
                this.SearchScrollStart := this.SearchSelectedIndex - visibleRows + 1
            this.SearchScrollStart := Max(1, Min(this.SearchScrollStart, total - visibleRows + 1))
        } else {
            this.SearchSelectedIndex := 1
            this.SearchScrollStart := 1
        }

        currentBadgeBg := this.Theme.IsDark ? "1A3147" : "D8EAFA"
        currentBadgeFg := this.Theme.Accent
        otherBadgeBg := this.Theme.IsDark ? "232832" : "EBEFF5"
        otherBadgeFg := this.Theme.IsDark ? "B4BCC8" : "5A6370"

        this.SearchEmptyLabel.Visible := (total = 0)

        Loop this.SearchMaxVisibleRows {
            rowIndex := A_Index
            slot := this.SearchRowSlots[rowIndex]
            if rowIndex > visibleRows {
                slot.Hit.Visible := false
                slot.Bg.Visible := false
                slot.AccentBar.Visible := false
                slot.Icon.Visible := false
                slot.Fallback.Visible := false
                slot.Title.Visible := false
                slot.Sub.Visible := false
                slot.Badge.Visible := false
                continue
            }

            itemIndex := this.SearchScrollStart + rowIndex - 1
            item := this.SearchItems[itemIndex]
            isSelected := (itemIndex = this.SearchSelectedIndex)

            slot.Hit.Visible := true
            slot.Bg.Visible := isSelected
            slot.AccentBar.Visible := isSelected

            iconKey := item.AppKey
            if slot.IconKey != iconKey {
                handle := GlobalSwitcherGetIcon(
                    item.ProcessPath,
                    Max(30, Round(30 * this.DpiScale)),
                    item.Window.Hwnd,
                    iconKey
                )
                slot.HasIcon := false
                if handle {
                    try {
                        slot.Icon.Value := "HICON:*" handle
                        slot.HasIcon := true
                    }
                }
                slot.Fallback.Text := StrUpper(SubStr(item.AppName, 1, 1))
                slot.IconKey := iconKey
            }
            slot.Icon.Visible := slot.HasIcon
            slot.Fallback.Visible := !slot.HasIcon

            winTitle := item.Window.Title != "" ? item.Window.Title : item.AppName
            slot.Title.Text := winTitle
            slot.Title.Visible := true

            subLabel := item.AppName
            if item.Window.State = "已最小化"
                subLabel .= " · 已最小化"
            slot.Sub.Text := subLabel
            slot.Sub.Visible := true

            slot.Badge.Opt("Background" (item.IsCurrentDesktop ? currentBadgeBg : otherBadgeBg))
            slot.Badge.SetFont("s8 Bold c" (item.IsCurrentDesktop ? currentBadgeFg : otherBadgeFg), "Segoe UI Variable Text")
            slot.Badge.Text := item.DesktopBadge
            slot.Badge.Visible := true

            ; 选中态背景切换后刷新透明文字控件，防止背景色块遮挡文字。
            slot.Title.Redraw()
            slot.Sub.Redraw()
        }

        bodyHeight := total = 0 ? 64 : Max(296, visibleRows * rowHeight + 14)
        footerY := headerHeight + bodyHeight
        this.SearchPreviewDivider.Move(rightPaneX - 9, headerHeight + 10, 1, Max(1, bodyHeight - 20))
        this.SearchPreviewDivider.Visible := (total > 0)
        this.SearchFooterDivider.Move(14, footerY, searchWidth - 28, 1)
        this.SearchFooterDivider.Visible := true
        this.SearchFooterBar.Move(18, footerY + 3, searchWidth - 36, 24)
        this.SearchFooterBar.Visible := true

        searchHeight := footerY + footerHeight
        physW := Round(searchWidth * this.DpiScale)
        physH := Round(searchHeight * this.DpiScale)
        searchX := this.WorkArea.Left + Floor((this.WorkArea.Right - this.WorkArea.Left - physW) / 2)
        searchY := this.MainY + Round((this.MainHeight + 14) * this.DpiScale)
        if searchY + physH > this.WorkArea.Bottom - 12
            searchY := Max(this.WorkArea.Top + 12, this.WorkArea.Bottom - physH - 12)
        this.SearchGui.Show("x" searchX " y" searchY " w" searchWidth " h" searchHeight " NoActivate")

        this.UpdateSearchPreview(rightPaneX, rightPaneWidth, headerHeight)
    }

    ClearSearchPreviewThumbnail() {
        if this.SearchPreviewThumbnail {
            UnregisterDwmThumbnail(this.SearchPreviewThumbnail)
            this.SearchPreviewThumbnail := 0
        }
        this.SearchPreviewHwnd := 0
    }

    UpdateSearchPreview(rightPaneX, rightPaneWidth, headerHeight) {
        if !IsObject(this.SearchGui)
            return

        if this.SearchItems.Length = 0 {
            this.ClearSearchPreviewThumbnail()
            this.SearchPreviewCard.Visible := false
            this.SearchPreviewIcon.Visible := false
            this.SearchPreviewFallbackText.Visible := false
            this.SearchPreviewTitle.Visible := false
            this.SearchPreviewMeta.Visible := false
            return
        }

        item := this.SearchItems[this.SearchSelectedIndex]
        win := item.Window

        this.SearchPreviewCard.Visible := true
        this.SearchPreviewTitle.Text := win.Title != "" ? win.Title : item.AppName
        this.SearchPreviewTitle.Visible := true
        metaText := item.AppName "  ·  " item.DesktopBadge
        if win.State = "已最小化"
            metaText .= "  ·  已最小化"
        this.SearchPreviewMeta.Text := metaText
        this.SearchPreviewMeta.Visible := true

        thumbX := rightPaneX + 6
        thumbY := headerHeight + 18
        thumbW := rightPaneWidth - 12
        thumbH := 206

        if win.State != "已最小化" {
            if this.SearchPreviewHwnd = win.Hwnd && this.SearchPreviewThumbnail {
                if UpdateDwmThumbnail(this.SearchPreviewThumbnail, this.SearchGui.Hwnd, thumbX, thumbY, thumbW, thumbH) {
                    this.SearchPreviewIcon.Visible := false
                    this.SearchPreviewFallbackText.Visible := false
                    return
                }
            }
            this.ClearSearchPreviewThumbnail()
            thumb := RegisterDwmThumbnail(this.SearchGui.Hwnd, win.Hwnd, thumbX, thumbY, thumbW, thumbH)
            if thumb {
                this.SearchPreviewThumbnail := thumb
                this.SearchPreviewHwnd := win.Hwnd
                this.SearchPreviewIcon.Visible := false
                this.SearchPreviewFallbackText.Visible := false
                return
            }
        } else {
            this.ClearSearchPreviewThumbnail()
        }

        ; 最小化窗口或 DWM 缩略图不可用时显示居中大图标与柔和说明。
        if this.SearchPreviewIconKey != item.AppKey {
            bigIcon := GlobalSwitcherGetIcon(
                item.ProcessPath,
                Max(48, Round(48 * this.DpiScale)),
                win.Hwnd,
                item.AppKey
            )
            if bigIcon {
                try this.SearchPreviewIcon.Value := "HICON:*" bigIcon
            }
            this.SearchPreviewIconKey := item.AppKey
        }
        this.SearchPreviewIcon.Visible := true
        this.SearchPreviewFallbackText.Text := win.State = "已最小化" ? "窗口已最小化，按 Enter 恢复并切换" : "实时预览不可用，按 Enter 直接切换"
        this.SearchPreviewFallbackText.Visible := true
    }

    SyncDesktopHighlightToSearchSelection() {
        if this.Closed || !this.SearchMode || this.SearchItems.Length = 0
            return
        item := this.SearchItems[this.SearchSelectedIndex]
        if item.DesktopNum >= 1 && item.DesktopNum <= this.Desktops.Length
            && item.DesktopNum != this.SelectedDesktopIndex {
            this.SelectedDesktopIndex := item.DesktopNum
            this.EnsureDesktopVisible()
            this.BuildDesktopStrip()
            this.PositionAndShowDesktopStrip(false, true)
            this.UpdateDesktopSelection()
        }
    }

    FlushPendingSearchFilter() {
        if this.Closed || !this.SearchMode || !IsObject(this.SearchEdit)
            return
        if Trim(this.SearchEdit.Value) != this.SearchQuery {
            if this.SearchDebounceTimer
                SetTimer this.SearchDebounceTimer, 0
            this.ApplySearchFilter()
        }
    }

    MoveSearchSelection(delta) {
        this.FlushPendingSearchFilter()
        if this.Closed || !this.SearchMode || this.SearchItems.Length = 0
            return
        next := this.SearchSelectedIndex + delta
        while next < 1
            next += this.SearchItems.Length
        while next > this.SearchItems.Length
            next -= this.SearchItems.Length
        this.SearchSelectedIndex := next
        this.RenderSearchResults()
        this.SyncDesktopHighlightToSearchSelection()
    }

    MoveSearchBoundary(toEnd := false) {
        if this.Closed || !this.SearchMode || this.SearchItems.Length = 0
            return
        this.SearchSelectedIndex := toEnd ? this.SearchItems.Length : 1
        this.RenderSearchResults()
        this.SyncDesktopHighlightToSearchSelection()
    }

    OnSearchRowClick(rowIndex, *) {
        if this.Closed || !this.SearchMode
            return
        itemIndex := this.SearchScrollStart + rowIndex - 1
        if itemIndex < 1 || itemIndex > this.SearchItems.Length
            return
        this.SearchSelectedIndex := itemIndex
        this.CommitSearchSelection()
    }

    CommitSearchSelection() {
        this.FlushPendingSearchFilter()
        if this.Closed || !this.SearchMode || this.SearchItems.Length = 0
            return
        item := this.SearchItems[this.SearchSelectedIndex]
        this.Close()
        ActivateWindowRecord(item.Window)
    }

    CloseSelectedSearchWindow() {
        this.FlushPendingSearchFilter()
        if this.Closed || !this.SearchMode || this.SearchItems.Length = 0
            return
        keepIndex := this.SearchSelectedIndex
        item := this.SearchItems[keepIndex]
        if !DllCall("user32\PostMessageW", "Ptr", item.Window.Hwnd, "UInt", 0x10, "Ptr", 0, "Ptr", 0, "Int") {
            errorCode := A_LastError
            message := errorCode = 5
                ? "系统拒绝关闭请求。请以管理员权限运行脚本后重试。"
                : "关闭请求失败。窗口可能已关闭，或应用无法响应。"
            TrayTip message, "虚拟桌面切换面板", 2
            return
        }
        this.TrackPendingClose(item.Window.Hwnd, "search", keepIndex)
    }

    RefreshSearchSnapshot(keepIndex := 1) {
        if this.Closed
            return
        this.RefreshTimer := 0
        this.Snapshot := GetVirtualDesktopSnapshot(this.OriginHwnd)
        this.Monitors := this.Snapshot.Monitors
        this.Desktops := this.Snapshot.Desktops
        this.SelectedDesktopIndex := Min(Max(1, this.SelectedDesktopIndex), this.Desktops.Length)
        this.EnsureDesktopVisible()
        this.BuildDesktopStrip()
        this.PositionAndShowDesktopStrip(false, true)
        this.ResetOutlineAnimation(this.DesktopAnimation)
        this.UpdateDesktopSelection()
        if !this.SearchMode
            return
        this.SearchItems := SearchVirtualDesktopItems(this.Snapshot, this.SearchQuery)
        this.SearchSelectedIndex := this.SearchItems.Length > 0
            ? Min(Max(1, keepIndex), this.SearchItems.Length)
            : 1
        this.RenderSearchResults()
        this.SyncDesktopHighlightToSearchSelection()
    }

    HandleSearchEscape() {
        if this.Closed || !this.SearchMode
            return
        this.ExitSearchMode()
    }

    ExitSearchMode() {
        if this.Closed || !this.SearchMode
            return
        SetTimer this.SearchDebounceTimer, 0
        this.ClearSearchPreviewThumbnail()
        this.SearchMode := false
        this.SearchQuery := ""
        if IsObject(this.SearchEdit)
            this.SearchEdit.Value := ""
        if IsObject(this.SearchGui)
            try this.SearchGui.Hide()
        this.UpdateHintBarText()
        if this.ShouldShowAppBar()
            this.BuildAndShowAppBar(false)
        if this.AppPreviewExpanded
            this.ShowAppWindowPreviews(false)
        this.FocusCheckReadyAt := A_TickCount + 200
        try WinActivate "ahk_id " this.Window.Hwnd
    }

    ClearDynamicThumbIcons() {
        for iconHandle in this.DynamicThumbIcons {
            if iconHandle
                try DllCall("user32\DestroyIcon", "Ptr", iconHandle)
        }
        this.DynamicThumbIcons := []
    }

    ClearOwnedIcons() {
        this.ClearDynamicThumbIcons()
        for iconHandle in this.OwnedIcons {
            if iconHandle
                try DllCall("user32\DestroyIcon", "Ptr", iconHandle)
        }
        this.OwnedIcons := []
    }

    Close() {
        if this.Closed
            return
        this.Closed := true
        if this.FocusWatcher {
            SetTimer this.FocusWatcher, 0
            this.FocusWatcher := 0
        }
        if this.RefreshTimer {
            SetTimer this.RefreshTimer, 0
            this.RefreshTimer := 0
        }
        if this.CloseWatcher {
            SetTimer this.CloseWatcher, 0
            this.CloseWatcher := 0
        }
        this.PendingCloses.Clear()
        if this.SearchDebounceTimer {
            SetTimer this.SearchDebounceTimer, 0
            this.SearchDebounceTimer := 0
        }
        for anim in [this.DesktopAnimation, this.AppAnimation, this.PreviewAnimation] {
            this.ResetOutlineAnimation(anim)
            anim.Timer := 0
            anim.Outline := 0
        }
        for slot in this.PreviewSlots {
            if slot.Thumbnail {
                UnregisterDwmThumbnail(slot.Thumbnail)
                slot.Thumbnail := 0
            }
        }
        this.ClearSearchPreviewThumbnail()
        UnregisterDwmThumbnails(this.Thumbnails)
        this.Thumbnails := []
        this.ClearOwnedIcons()

        for win in [this.PreviewOutline, this.AppOutline, this.DesktopOutline, this.SearchGui, this.PreviewGui, this.AppBarGui, this.Window] {
            if IsObject(win)
                try win.Destroy()
        }
        if this.SearchIconHandle {
            try DllCall("user32\DestroyIcon", "Ptr", this.SearchIconHandle)
            this.SearchIconHandle := 0
        }
        this.PreviewOutline := 0
        this.AppOutline := 0
        this.DesktopOutline := 0
        this.SearchGui := 0
        this.SearchEdit := 0
        this.SearchCountText := 0
        this.SearchEmptyLabel := 0
        this.SearchFooterBar := 0
        this.SearchFooterDivider := 0
        this.SearchPreviewDivider := 0
        this.SearchPreviewCard := 0
        this.SearchPreviewIcon := 0
        this.SearchPreviewFallbackText := 0
        this.SearchPreviewTitle := 0
        this.SearchPreviewMeta := 0
        this.SearchRowSlots := []
        this.SearchItems := []
        this.PreviewGui := 0
        this.AppBarGui := 0
        this.Window := 0
        this.Snapshot := 0
        this.Desktops := []
        this.Monitors := []
        this.DesktopCards := []
        this.PreviewCards := []
    }
}

; --- 切桌面轻量 OSD（不抢焦点、自动淡出） ---
class VirtualDesktopOsd {
    __New(desktopNum, desktopCount, desktopName) {
        global VIRTUAL_DESKTOP_OSD_DURATION_MS
        this.Closed := false
        this.Theme := GetWindowSwitcherTheme()
        primaryDisplay := GlobalSwitcherGetPrimaryDisplay()
        this.WorkArea := primaryDisplay.WorkArea
        this.DpiScale := primaryDisplay.DpiScale
        this.HideTimer := ObjBindMethod(this, "Close")

        this.Window := Gui("+AlwaysOnTop -Caption +ToolWindow +E0x08000000", "虚拟桌面提示")
        this.Window.BackColor := GetWindowSwitcherBackColor(this.Theme)
        this.Window.MarginX := 0
        this.Window.MarginY := 0
        ApplyWindowSwitcherBackdrop(this.Window.Hwnd, this.Theme.IsDark)

        paddingX := 14
        paddingY := 10
        dotCount := Min(Max(1, desktopCount), 12)
        dotW := 16
        dotGap := 6
        dotsTotalW := dotCount * dotW + Max(0, dotCount - 1) * dotGap
        width := Max(216, dotsTotalW + paddingX * 2)
        height := 62

        badgeTextColor := this.Theme.IsDark ? "101010" : "FFFFFF"
        badge := this.Window.AddText(
            "x" paddingX " y" paddingY " w24 h22 Center 0x200 Background" this.Theme.Accent,
            String(desktopNum)
        )
        badge.SetFont("s9 Bold c" badgeTextColor, "Segoe UI Variable Text")
        SetRoundedControl(badge.Hwnd, 5)

        titleBg := this.Window.AddText(
            "x" (paddingX + 32) " y" paddingY " w" (width - paddingX * 2 - 32) " h22 0x200 0x4000 Background" this.Theme.Footer,
            "  " desktopName
        )
        titleBg.SetFont("s9.5 w600 c" this.Theme.Title, "Segoe UI Variable Text")
        SetRoundedControl(titleBg.Hwnd, 5)

        dotStartX := Floor((width - dotsTotalW) / 2)
        dotY := paddingY + 32
        Loop dotCount {
            isCurrent := (A_Index = desktopNum)
            dotColor := isCurrent ? this.Theme.Accent : this.Theme.Border
            dotCtrl := this.Window.AddText(
                "x" (dotStartX + (A_Index - 1) * (dotW + dotGap)) " y" dotY " w" dotW " h5 Background" dotColor
            )
            SetRoundedControl(dotCtrl.Hwnd, 3)
        }

        physW := Round(width * this.DpiScale)
        physH := Round(height * this.DpiScale)
        x := this.WorkArea.Left + Floor((this.WorkArea.Right - this.WorkArea.Left - physW) / 2)
        y := this.WorkArea.Bottom - physH - Round(42 * this.DpiScale)

        this.Window.Show("x" x " y" y " w" width " h" height " NoActivate")
        duration := Max(250, Round(VIRTUAL_DESKTOP_OSD_DURATION_MS))
        SetTimer this.HideTimer, -duration
    }

    Close() {
        if this.Closed
            return
        this.Closed := true
        if this.HideTimer {
            SetTimer this.HideTimer, 0
            this.HideTimer := 0
        }
        if IsObject(this.Window)
            try this.Window.Destroy()
        this.Window := 0
    }
}
