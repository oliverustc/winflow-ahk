#Requires AutoHotkey v2.0
#Include %A_ScriptDir%\config\user_config.ahk
#Include %A_ScriptDir%\lib\hotkey_registry.ahk
#Include %A_ScriptDir%\lib\switcher_appearance.ahk
#Include %A_ScriptDir%\lib\curtain_gpu.ahk

/*
通用多屏隐私模糊时钟幕布模块（按屏幕使用 D3D11，硬件捕获不可用时回退 GDI+）。

定位：短暂离座或旁人靠近时一键模糊当前所有显示器并居中显示时间，非系统级安全锁屏。
配置项定义见 config/defaults.ahk（个人覆盖写入 config/user_config.local.ahk）：
- USER_HOTKEYS["privacy_curtain"]: 开启 / 关闭热键（默认左 Alt + Shift + L）
- PRIVACY_CURTAIN_ENABLED: 总开关（默认 true）
- PRIVACY_CURTAIN_EXIT_HOTKEY: 遮罩激活时的解除热键（默认 "Esc"）
- PRIVACY_CURTAIN_BLUR_RADIUS: 高斯模糊半径（默认 20，范围 6~60）
- PRIVACY_CURTAIN_DIM_ALPHA: 暗色滤镜不透明度（默认 96，范围 0~240）
- PRIVACY_CURTAIN_CLOCK_MODE: 时钟显示策略（"primary" 主屏 / "active" 当前活动屏 / "all" 全部屏幕）
- PRIVACY_CURTAIN_SHOW_SECONDS: 是否显示秒数（默认 false）
- PRIVACY_CURTAIN_SHOW_HINT: 是否在底部显示极淡退出提示（默认 true）
- PRIVACY_CURTAIN_DOUBLE_CLICK_EXIT: 是否允许双击鼠标左键退出（默认 true）
- PRIVACY_CURTAIN_FADE_DURATION_MS: 时钟、日期与提示的淡入时长（ms，0 = 立即显示），背景始终直接遮挡
*/

global activePrivacyCurtain := 0

class PrivacyBlurCurtain {
    static WEEKDAYS := ["星期日", "星期一", "星期二", "星期三", "星期四", "星期五", "星期六"]
    static WM_LBUTTONDOWN := 0x0201
    static WM_DISPLAYCHANGE := 0x007E
    static WM_POWERBROADCAST := 0x0218
    static WM_WTSSESSION_CHANGE := 0x02B1
    static WM_DPICHANGED := 0x02E0
    static WTS_SESSION_LOCK := 0x7
    static PBT_APMSUSPEND := 0x4
    static PBT_APMRESUMEAUTOMATIC := 0x12

    __New(config) {
        this.blurRadius := Max(6, Min(60, Integer(config.BlurRadius)))
        this.dimAlpha := Max(0, Min(240, Integer(config.DimAlpha)))
        this.showSeconds := !!config.ShowSeconds
        mode := StrLower(Trim(String(config.ClockMode)))
        this.clockMode := (mode = "all" || mode = "active") ? mode : "primary"
        this.showHint := !!config.ShowHint
        this.doubleClickExit := !!config.DoubleClickExit
        this.fadeDurationMs := Max(0, Min(500, Integer(config.FadeDurationMs)))
        this.exitHotkeyLabel := Trim(String(config.ExitHotkeyLabel))

        this.isOpen := false
        this.screens := []
        this.hwndSet := Map()
        this.primaryHwnd := 0
        this.prevActiveHwnd := 0
        this.wtsRegisteredHwnd := 0
        this.lastTimeText := ""
        this.lastDateText := ""
        this.lastToggleTick := 0
        this.lastClickTick := 0
        this.lastClickX := 0
        this.lastClickY := 0
        this.fadeStartTick := 0
        this.textAlpha := 255
        this._busy := false

        this._clockTimerFn := ObjBindMethod(this, "_OnClockTick")
        this._fadeTimerFn := ObjBindMethod(this, "_OnFadeTick")
        this._closeAsyncFn := ObjBindMethod(this, "Close")
        this._wmLButtonDownFn := ObjBindMethod(this, "_OnLButtonDown")
        this._wmSessionChangeFn := ObjBindMethod(this, "_OnSessionChange")
        this._wmDisplayChangeFn := ObjBindMethod(this, "_OnDisplayChange")
        this._wmPowerBroadcastFn := ObjBindMethod(this, "_OnPowerBroadcast")
        this._wmDpiChangedFn := ObjBindMethod(this, "_OnDpiChanged")
    }

    Toggle() {
        now := A_TickCount
        if (now - this.lastToggleTick) < 250
            return
        this.lastToggleTick := now

        if this.isOpen
            this.Close()
        else
            this.Open()
    }

    Open() {
        if this.isOpen || this._busy
            return
        this._busy := true
        prevDpiCtx := this._EnterPerMonitorDpiContext()
        try {
            if !EnsureSwitcherGdiPlus()
                return

            this._CloseOtherOverlays()
            this.prevActiveHwnd := WinExist("A")

            monitors := this._EnumerateMonitors()
            if monitors.Length = 0
                return

            clockTargets := this._SelectClockTargets(monitors, this.prevActiveHwnd)
            ; 先完成所有截屏，再显示不透明背景。字体初始化与文字动画都放在遮挡之后。
            sessions := Map()
            try sessions := CurtainGpu.Begin(monitors)
            try {
                for idx, mon in monitors {
                    entry := this._BuildScreenEntry(mon, clockTargets.Has(idx), sessions.Get(mon.Handle, 0))
                    if IsObject(entry)
                        this.screens.Push(entry)
                }
            } finally {
                ; 显示期间不继续获取桌面帧。
                sessions.Clear()
            }

            if this.screens.Length = 0
                return

            this.hwndSet := Map()
            this.primaryHwnd := 0

            for entry in this.screens {
                this.hwndSet[entry.Hwnd] := true
                if entry.ShowClock && !this.primaryHwnd
                    this.primaryHwnd := entry.Hwnd
                else if entry.IsPrimary && !this.primaryHwnd
                    this.primaryHwnd := entry.Hwnd
                this._CommitLayeredFrame(entry)
            }

            for entry in this.screens {
                ; HWND_TOPMOST (-1) | SWP_SHOWWINDOW (0x40) | SWP_NOACTIVATE (0x10)
                DllCall(
                    "user32\SetWindowPos",
                    "Ptr", entry.Hwnd,
                    "Ptr", -1,
                    "Int", entry.Left,
                    "Int", entry.Top,
                    "Int", entry.Width,
                    "Int", entry.Height,
                    "UInt", 0x0050
                )
            }
            for entry in this.screens
                this._TryPinWindow(entry.Hwnd)

            if !this.primaryHwnd
                this.primaryHwnd := this.screens[1].Hwnd

            this.isOpen := true
            this.lastClickTick := 0

            if this.doubleClickExit
                OnMessage(PrivacyBlurCurtain.WM_LBUTTONDOWN, this._wmLButtonDownFn)
            OnMessage(PrivacyBlurCurtain.WM_DISPLAYCHANGE, this._wmDisplayChangeFn)
            OnMessage(PrivacyBlurCurtain.WM_POWERBROADCAST, this._wmPowerBroadcastFn)
            OnMessage(PrivacyBlurCurtain.WM_DPICHANGED, this._wmDpiChangedFn)
            if this.primaryHwnd {
                OnMessage(PrivacyBlurCurtain.WM_WTSSESSION_CHANGE, this._wmSessionChangeFn)
                if DllCall("wtsapi32\WTSRegisterSessionNotification", "Ptr", this.primaryHwnd, "UInt", 0, "Int")
                    this.wtsRegisteredHwnd := this.primaryHwnd
                try DllCall("user32\SetForegroundWindow", "Ptr", this.primaryHwnd)
            }

            this.lastTimeText := this._FormatTime()
            this.lastDateText := this._FormatDate()
            this.textAlpha := this.fadeDurationMs > 0 ? 28 : 255
            this._RenderClocks()
            if !this.isOpen
                return
            SetTimer(this._clockTimerFn, 250)
            if this.fadeDurationMs > 0 {
                this.fadeStartTick := A_TickCount
                SetTimer(this._fadeTimerFn, 10)
            }
        } catch {
            this.Close(false)
        } finally {
            this._LeaveDpiContext(prevDpiCtx)
            this._busy := false
        }
    }

    Close(restoreFocus := true) {
        SetTimer(this._clockTimerFn, 0)
        SetTimer(this._fadeTimerFn, 0)
        SetTimer(this._closeAsyncFn, 0)

        try OnMessage(PrivacyBlurCurtain.WM_LBUTTONDOWN, this._wmLButtonDownFn, 0)
        try OnMessage(PrivacyBlurCurtain.WM_DISPLAYCHANGE, this._wmDisplayChangeFn, 0)
        try OnMessage(PrivacyBlurCurtain.WM_POWERBROADCAST, this._wmPowerBroadcastFn, 0)
        try OnMessage(PrivacyBlurCurtain.WM_DPICHANGED, this._wmDpiChangedFn, 0)
        try OnMessage(PrivacyBlurCurtain.WM_WTSSESSION_CHANGE, this._wmSessionChangeFn, 0)

        if this.wtsRegisteredHwnd {
            try DllCall("wtsapi32\WTSUnRegisterSessionNotification", "Ptr", this.wtsRegisteredHwnd)
            this.wtsRegisteredHwnd := 0
        }

        prevHwnd := this.prevActiveHwnd
        wasOpen := this.isOpen
        this.isOpen := false
        this.primaryHwnd := 0
        this.prevActiveHwnd := 0
        this.hwndSet := Map()

        for entry in this.screens
            this._DisposeScreenEntry(entry)
        this.screens := []

        if wasOpen && restoreFocus && prevHwnd && WinExist("ahk_id " prevHwnd) {
            try WinActivate("ahk_id " prevHwnd)
        }
    }

    ; 临时将当前线程切为 Per-Monitor DPI Aware v2 (-4)，避免异构多屏下 Windows 按 System DPI 虚拟化副屏坐标。
    ; 仅作用于本模块探测、建窗与提交，finally 立即恢复原上下文，不影响其他模块。
    _EnterPerMonitorDpiContext() {
        try return DllCall("user32\SetThreadDpiAwarenessContext", "Ptr", -4, "Ptr")
        return 0
    }

    _LeaveDpiContext(prevCtx) {
        if prevCtx
            try DllCall("user32\SetThreadDpiAwarenessContext", "Ptr", prevCtx, "Ptr")
    }

    _CloseOtherOverlays() {
        global activeAppWindowSwitcher, activeGlobalAppSwitcher
        global activeVirtualDesktopPanel, activeHotkeyCheatsheet

        if IsSet(activeAppWindowSwitcher) && IsObject(activeAppWindowSwitcher) && !activeAppWindowSwitcher.Closed
            try activeAppWindowSwitcher.Close()
        if IsSet(activeGlobalAppSwitcher) && IsObject(activeGlobalAppSwitcher) && !activeGlobalAppSwitcher.Closed
            try activeGlobalAppSwitcher.Close()
        if IsSet(activeVirtualDesktopPanel) && IsObject(activeVirtualDesktopPanel) && !activeVirtualDesktopPanel.Closed
            try activeVirtualDesktopPanel.Close()
        if IsSet(CloseHotkeyCheatsheetIfOpen)
            try CloseHotkeyCheatsheetIfOpen(false)
    }

    _TryPinWindow(hwnd) {
        if IsSet(VD) && IsObject(VD) {
            try VD.PinWindow("ahk_id " hwnd)
        }
    }

    ; 直接使用 Win32 EnumDisplayMonitors 实时探测全部活动物理显示器（兼容单屏、多外接屏、负坐标与异构 DPI）。
    _EnumerateMonitors() {
        monitors := []
        cb := CallbackCreate(EnumProc, "Fast", 4)
        if !cb
            return monitors

        EnumProc(hMon, hdc, lprc, dwData) {
            mi := Buffer(40, 0)
            NumPut("UInt", 40, mi, 0)
            if !DllCall("user32\GetMonitorInfoW", "Ptr", hMon, "Ptr", mi, "Int")
                return 1

            left := NumGet(mi, 4, "Int")
            top := NumGet(mi, 8, "Int")
            right := NumGet(mi, 12, "Int")
            bottom := NumGet(mi, 16, "Int")
            flags := NumGet(mi, 36, "UInt")
            w := right - left
            h := bottom - top
            if w <= 0 || h <= 0
                return 1

            dpiX := 96
            dpiY := 96
            try DllCall(
                "shcore\GetDpiForMonitor",
                "Ptr", hMon,
                "Int", 0, ; MDT_EFFECTIVE_DPI
                "UInt*", &dpiX,
                "UInt*", &dpiY,
                "Int"
            )

            monitors.Push({
                Index: monitors.Length + 1,
                Handle: hMon,
                IsPrimary: (flags & 1) != 0,
                IsPortrait: h > w,
                Left: left,
                Top: top,
                Width: w,
                Height: h,
                DpiScale: dpiX > 0 ? dpiX / 96.0 : 1.0
            })
            return 1
        }

        try DllCall("user32\EnumDisplayMonitors", "Ptr", 0, "Ptr", 0, "Ptr", cb, "Ptr", 0, "Int")
        finally CallbackFree(cb)
        return monitors
    }

    _ResolveActiveMonitorHandle(prevHwnd) {
        if prevHwnd && WinExist("ahk_id " prevHwnd) {
            hMon := DllCall("user32\MonitorFromWindow", "Ptr", prevHwnd, "UInt", 2, "Ptr")
            if hMon
                return hMon
        }
        pt := Buffer(8, 0)
        if DllCall("user32\GetCursorPos", "Ptr", pt, "Int") {
            hMon := DllCall("user32\MonitorFromPoint", "Int64", NumGet(pt, 0, "Int64"), "UInt", 2, "Ptr")
            if hMon
                return hMon
        }
        return 0
    }

    _SelectClockTargets(monitors, prevHwnd) {
        targets := Map()
        if monitors.Length = 1 || this.clockMode = "all" {
            for idx, _ in monitors
                targets[idx] := true
            return targets
        }

        if this.clockMode = "active" {
            activeHandle := this._ResolveActiveMonitorHandle(prevHwnd)
            if activeHandle {
                for idx, mon in monitors {
                    if mon.Handle = activeHandle {
                        targets[idx] := true
                        return targets
                    }
                }
            }
        }

        for idx, mon in monitors {
            if mon.IsPrimary {
                targets[idx] := true
                return targets
            }
        }

        ; 异常拓扑兜底：确保至少有一块屏幕展示时钟。
        targets[1] := true
        return targets
    }

    _BuildScreenEntry(mon, showClock, session := 0) {
        w := mon.Width
        h := mon.Height

        guiObj := Gui("-DPIScale -Caption +AlwaysOnTop +ToolWindow +E0x00080000")
        guiObj.OnEvent("Close", (*) => this.Close())
        guiObj.Show("x" mon.Left " y" mon.Top " w" w " h" h " Hide")
        hwnd := guiObj.Hwnd

        renderInfo := this._CreateTopDownDib(w, h)
        if !renderInfo {
            try guiObj.Destroy()
            return 0
        }

        rendered := false
        if session {
            try rendered := session.Device.Render(session, mon, this.blurRadius, this.dimAlpha, renderInfo.Bits)
            catch
                CurtainGpu.ResetIfRemoved(session.Device)
        }
        if !rendered
            try rendered := this._CaptureBlurredBackground(mon.Left, mon.Top, w, h, renderInfo.Bits)
        ; 两种捕获都失败时用不透明黑色遮挡，绝不提交未处理的桌面帧。
        if !rendered
            DllCall("ntdll\RtlZeroMemory", "Ptr", renderInfo.Bits, "UPtr", w * h * 4)

        return {
            Gui: guiObj,
            Hwnd: hwnd,
            IsPrimary: mon.IsPrimary,
            IsPortrait: mon.IsPortrait,
            ShowClock: showClock,
            Left: mon.Left,
            Top: mon.Top,
            Width: w,
            Height: h,
            DpiScale: mon.DpiScale,
            RenderDC: renderInfo.DC,
            RenderDib: renderInfo.Dib,
            OldBitmap: renderInfo.OldBitmap,
            RenderBits: renderInfo.Bits,
            BgBuffer: 0,
            ByteSize: w * h * 4
        }
    }

    _CreateTopDownDib(w, h) {
        screenDC := DllCall("user32\GetDC", "Ptr", 0, "Ptr")
        if !screenDC
            return 0
        memDC := 0
        dib := 0
        oldBmp := 0
        try {
            memDC := DllCall("gdi32\CreateCompatibleDC", "Ptr", screenDC, "Ptr")
            if !memDC
                return 0

            bmi := Buffer(40, 0)
            NumPut("UInt", 40, bmi, 0)
            NumPut("Int", w, bmi, 4)
            NumPut("Int", -h, bmi, 8) ; top-down DIB
            NumPut("UShort", 1, bmi, 12)
            NumPut("UShort", 32, bmi, 14)

            pBits := 0
            dib := DllCall(
                "gdi32\CreateDIBSection",
                "Ptr", memDC,
                "Ptr", bmi,
                "UInt", 0,
                "Ptr*", &pBits,
                "Ptr", 0,
                "UInt", 0,
                "Ptr"
            )
            if !dib || !pBits {
                DllCall("gdi32\DeleteDC", "Ptr", memDC)
                return 0
            }
            oldBmp := DllCall("gdi32\SelectObject", "Ptr", memDC, "Ptr", dib, "Ptr")
            return {DC: memDC, Dib: dib, OldBitmap: oldBmp, Bits: pBits}
        } finally {
            DllCall("user32\ReleaseDC", "Ptr", 0, "Ptr", screenDC)
        }
    }

    _DestroyDib(info) {
        if !IsObject(info)
            return
        if info.OldBitmap && info.DC
            try DllCall("gdi32\SelectObject", "Ptr", info.DC, "Ptr", info.OldBitmap)
        if info.Dib
            try DllCall("gdi32\DeleteObject", "Ptr", info.Dib)
        if info.DC
            try DllCall("gdi32\DeleteDC", "Ptr", info.DC)
    }

    _DisposeScreenEntry(entry) {
        if !IsObject(entry)
            return
        if entry.OldBitmap && entry.RenderDC
            try DllCall("gdi32\SelectObject", "Ptr", entry.RenderDC, "Ptr", entry.OldBitmap)
        if entry.RenderDib
            try DllCall("gdi32\DeleteObject", "Ptr", entry.RenderDib)
        if entry.RenderDC
            try DllCall("gdi32\DeleteDC", "Ptr", entry.RenderDC)
        entry.BgBuffer := 0
        if IsObject(entry.Gui)
            try entry.Gui.Destroy()
    }

    ; 按 960px 基准长边做镜像扩边、真高斯模糊与暗角，最后由 WIC 高速平滑放大。
    ; 部分系统的 GDI+ 在半径 < 20 时只做水平模糊。限制回退路径的工作量，小半径时允许稍强的遮挡。
    _CaptureBlurredBackground(srcX, srcY, w, h, targetBits) {
        longEdge := Max(w, h)
        if this.blurRadius < 20 {
            targetLong := Min(longEdge, 1200, Round(960.0 * 20.0 / this.blurRadius))
            radius := 20.0
        } else {
            targetLong := Min(longEdge, 960)
            radius := Float(this.blurRadius)
        }
        scaleRatio := targetLong / longEdge
        workW := Max(1, Round(w * scaleRatio))
        workH := Max(1, Round(h * scaleRatio))

        pad := Max(16, Min(64, Ceil(radius * 1.4)))
        padW := workW + pad * 2
        padH := workH + pad * 2

        srcInfo := this._CreateTopDownDib(workW, workH)
        if !srcInfo
            return false

        screenDC := 0
        srcBmp := 0
        padBmp := 0
        padGfx := 0
        dstBmp := 0
        dstGfx := 0
        imgAttr := 0
        effect := 0
        dimBrush := 0
        vigPath := 0
        vigBrush := 0

        try {
            screenDC := DllCall("user32\GetDC", "Ptr", 0, "Ptr")
            if !screenDC
                return false

            ; 用 HALFTONE 仅做高质量降采样缩图（避免混叠锯齿），绝不用于放大。
            DllCall("gdi32\SetStretchBltMode", "Ptr", srcInfo.DC, "Int", 4) ; HALFTONE
            DllCall("gdi32\SetBrushOrgEx", "Ptr", srcInfo.DC, "Int", 0, "Int", 0, "Ptr", 0)
            if !DllCall(
                "gdi32\StretchBlt",
                "Ptr", srcInfo.DC, "Int", 0, "Int", 0, "Int", workW, "Int", workH,
                "Ptr", screenDC, "Int", srcX, "Int", srcY, "Int", w, "Int", h,
                "UInt", 0x40CC0020, ; SRCCOPY | CAPTUREBLT
                "Int"
            )
                return false

            ; 以 PixelFormat32bppRGB (0x22009) 包装，强制将屏幕像素视为完全不透明。
            if DllCall(
                "gdiplus\GdipCreateBitmapFromScan0",
                "Int", workW, "Int", workH, "Int", workW * 4, "Int", 0x22009, "Ptr", srcInfo.Bits,
                "Ptr*", &srcBmp, "Int"
            ) != 0
                return false

            if DllCall("gdiplus\GdipCreateImageAttributes", "Ptr*", &imgAttr, "Int") != 0
                return false
            DllCall("gdiplus\GdipSetImageAttributesWrapMode", "Ptr", imgAttr, "Int", 3, "UInt", 0, "Int", 0) ; WrapModeTileFlipXY

            ; Step 1: 向四周镜像延展 pad 像素，确保大半径高斯卷积在四边完全不漏黑边。
            padPixels := Buffer(padW * padH * 4, 0)
            if DllCall(
                "gdiplus\GdipCreateBitmapFromScan0",
                "Int", padW, "Int", padH, "Int", padW * 4, "Int", 0x26200A, "Ptr", padPixels,
                "Ptr*", &padBmp, "Int"
            ) != 0
                return false
            if DllCall("gdiplus\GdipGetImageGraphicsContext", "Ptr", padBmp, "Ptr*", &padGfx, "Int") != 0
                return false
            DllCall("gdiplus\GdipSetInterpolationMode", "Ptr", padGfx, "Int", 3)
            if DllCall(
                "gdiplus\GdipDrawImageRectRectI",
                "Ptr", padGfx, "Ptr", srcBmp,
                "Int", 0, "Int", 0, "Int", padW, "Int", padH,
                "Int", -pad, "Int", -pad, "Int", padW, "Int", padH,
                "Int", 2, "Ptr", imgAttr, "Ptr", 0, "Ptr", 0, "Int"
            ) != 0
                return false

            ; Step 2: 优先调用 Windows 原生 GDI+ 1.1 BlurEffect 做真高斯模糊；极老系统自动兜底多级双三次。
            appliedGaussian := false
            guid := Buffer(16, 0)
            DllCall("ole32\CLSIDFromString", "WStr", "{633C80A4-1843-482B-9EF2-BE2834C5FDD4}", "Ptr", guid, "Int")
            try {
                if DllCall("gdiplus\GdipCreateEffect", "Ptr", guid, "Ptr*", &effect, "Int") = 0 && effect {
                    params := Buffer(8, 0)
                    NumPut("Float", radius, params, 0)
                    NumPut("Int", 0, params, 4) ; expandEdge = false
                    if DllCall("gdiplus\GdipSetEffectParameters", "Ptr", effect, "Ptr", params, "UInt", 8, "Int") = 0 {
                        appliedGaussian := DllCall(
                            "gdiplus\GdipBitmapApplyEffect",
                            "Ptr", padBmp, "Ptr", effect, "Ptr", 0, "Int", 0, "Ptr", 0, "Ptr", 0, "Int"
                        ) = 0
                    }
                }
            }

            if !appliedGaussian && !this._FallbackPyramidBlur(padGfx, padBmp, padW, padH, imgAttr)
                return false

            ; Step 3: 在工作层叠加柔和暗色滤镜 + 极轻的边缘径向暗角。
            if this.dimAlpha > 0 {
                dimArgb := ((this.dimAlpha & 0xFF) << 24) | 0x0A0E16
                if DllCall("gdiplus\GdipCreateSolidFill", "UInt", dimArgb, "Ptr*", &dimBrush, "Int") = 0
                    DllCall("gdiplus\GdipFillRectangleI", "Ptr", padGfx, "Ptr", dimBrush, "Int", 0, "Int", 0, "Int", padW, "Int", padH)
            }
            if DllCall("gdiplus\GdipCreatePath", "Int", 0, "Ptr*", &vigPath, "Int") = 0 {
                ovX := Float(pad) - workW * 0.25
                ovY := Float(pad) - workH * 0.25
                ovW := workW * 1.5
                ovH := workH * 1.5
                DllCall("gdiplus\GdipAddPathEllipse", "Ptr", vigPath, "Float", ovX, "Float", ovY, "Float", ovW, "Float", ovH)
                if DllCall("gdiplus\GdipCreatePathGradientFromPath", "Ptr", vigPath, "Ptr*", &vigBrush, "Int") = 0 {
                    DllCall("gdiplus\GdipSetPathGradientCenterColor", "Ptr", vigBrush, "UInt", 0x00000000)
                    surr := Buffer(4, 0)
                    NumPut("UInt", 0x3404060A, surr, 0)
                    cnt := 1
                    DllCall("gdiplus\GdipSetPathGradientSurroundColorsWithCount", "Ptr", vigBrush, "Ptr", surr, "Int*", &cnt)
                    DllCall("gdiplus\GdipFillRectangleI", "Ptr", padGfx, "Ptr", vigBrush, "Int", 0, "Int", 0, "Int", padW, "Int", padH)
                }
            }

            ; Step 4: 完成工作层写入后，跳过镜像边框，直接输出到全屏 DIB。
            DllCall("gdiplus\GdipDeleteGraphics", "Ptr", padGfx)
            padGfx := 0
            stride := padW * 4
            origin := padPixels.Ptr + pad * stride + pad * 4
            if this._ScaleWithWic(origin, stride, workW, workH, targetBits, w, h)
                return true

            ; WIC 不可用时沿用 GDI+ 双线性放大。
            if DllCall(
                "gdiplus\GdipCreateBitmapFromScan0",
                "Int", w, "Int", h, "Int", w * 4, "Int", 0x22009, "Ptr", targetBits,
                "Ptr*", &dstBmp, "Int"
            ) != 0
                return false
            if DllCall("gdiplus\GdipGetImageGraphicsContext", "Ptr", dstBmp, "Ptr*", &dstGfx, "Int") != 0
                return false

            DllCall("gdiplus\GdipSetCompositingMode", "Ptr", dstGfx, "Int", 1) ; CompositingModeSourceCopy
            DllCall("gdiplus\GdipSetInterpolationMode", "Ptr", dstGfx, "Int", 3) ; InterpolationModeBilinear
            return DllCall(
                "gdiplus\GdipDrawImageRectRectI",
                "Ptr", dstGfx, "Ptr", padBmp,
                "Int", 0, "Int", 0, "Int", w, "Int", h,
                "Int", pad, "Int", pad, "Int", workW, "Int", workH,
                "Int", 2, "Ptr", 0, "Ptr", 0, "Ptr", 0, "Int"
            ) = 0
        } finally {
            if vigBrush
                DllCall("gdiplus\GdipDeleteBrush", "Ptr", vigBrush)
            if vigPath
                DllCall("gdiplus\GdipDeletePath", "Ptr", vigPath)
            if dimBrush
                DllCall("gdiplus\GdipDeleteBrush", "Ptr", dimBrush)
            if effect
                try DllCall("gdiplus\GdipDeleteEffect", "Ptr", effect)
            if dstGfx
                DllCall("gdiplus\GdipDeleteGraphics", "Ptr", dstGfx)
            if dstBmp
                DllCall("gdiplus\GdipDisposeImage", "Ptr", dstBmp)
            if padGfx
                DllCall("gdiplus\GdipDeleteGraphics", "Ptr", padGfx)
            if padBmp
                DllCall("gdiplus\GdipDisposeImage", "Ptr", padBmp)
            if imgAttr
                DllCall("gdiplus\GdipDisposeImageAttributes", "Ptr", imgAttr)
            if srcBmp
                DllCall("gdiplus\GdipDisposeImage", "Ptr", srcBmp)
            if screenDC
                DllCall("user32\ReleaseDC", "Ptr", 0, "Ptr", screenDC)
            this._DestroyDib(srcInfo)
        }
    }

    _ScaleWithWic(src, stride, srcW, srcH, dst, w, h) {
        bitmap := 0
        scaler := 0
        try {
            ; IWICImagingFactory，源像素已不透明，按 GUID_WICPixelFormat32bppBGR 读取。
            static factory := ComObject("{CACAF262-9370-4615-A13B-9F5539DA4C0A}", "{EC5EC8A9-C395-4314-9C77-54D7A935FF70}")
            static formatGuid := 0
            if !formatGuid {
                guidBuf := Buffer(16, 0)
                DllCall("ole32\CLSIDFromString", "WStr", "{6FDDC324-4E03-4BFE-B185-3D77768DC90E}", "Ptr", guidBuf)
                formatGuid := guidBuf
            }
            ; CreateBitmapFromMemory / CreateBitmapScaler（按紧致有效字节数传参，不依赖尾部 padding）
            bufSize := stride * (srcH - 1) + srcW * 4
            ComCall(20, factory, "UInt", srcW, "UInt", srcH, "Ptr", formatGuid, "UInt", stride,
                "UInt", bufSize, "Ptr", src, "Ptr*", &bitmap)
            ComCall(11, factory, "Ptr*", &scaler)
            ; IWICBitmapScaler::Initialize (Linear) / IWICBitmapSource::CopyPixels
            ComCall(8, scaler, "Ptr", bitmap, "UInt", w, "UInt", h, "UInt", 1)
            ComCall(7, scaler, "Ptr", 0, "UInt", w * 4, "UInt", w * h * 4, "Ptr", dst)
            return true
        } catch {
            return false
        } finally {
            if scaler
                ObjRelease(scaler)
            if bitmap
                ObjRelease(bitmap)
        }
    }

    _FallbackPyramidBlur(padGfx, padBmp, padW, padH, imgAttr) {
        smallW := Max(32, Round(padW / 8))
        smallH := Max(18, Round(padH / 8))
        smallBmp := 0
        smallGfx := 0
        try {
            if !this._CreateGdipBitmap(smallW, smallH, &smallBmp, &smallGfx)
                return false
            return this._DrawScaled(smallGfx, padBmp, padW, padH, smallW, smallH, imgAttr, 7)
                && this._DrawScaled(padGfx, smallBmp, smallW, smallH, padW, padH, imgAttr, 7)
        } finally {
            if smallGfx
                DllCall("gdiplus\GdipDeleteGraphics", "Ptr", smallGfx)
            if smallBmp
                DllCall("gdiplus\GdipDisposeImage", "Ptr", smallBmp)
        }
    }

    _CreateGdipBitmap(w, h, &bitmap, &graphics) {
        if DllCall(
            "gdiplus\GdipCreateBitmapFromScan0",
            "Int", w, "Int", h, "Int", 0, "Int", 0xE200B, "Ptr", 0,
            "Ptr*", &bitmap, "Int"
        ) != 0
            return false
        if DllCall("gdiplus\GdipGetImageGraphicsContext", "Ptr", bitmap, "Ptr*", &graphics, "Int") != 0
            return false
        return true
    }

    _DrawScaled(graphics, srcImage, srcW, srcH, dstW, dstH, imgAttr, interpMode := 7) {
        DllCall("gdiplus\GdipSetInterpolationMode", "Ptr", graphics, "Int", interpMode)
        DllCall("gdiplus\GdipSetPixelOffsetMode", "Ptr", graphics, "Int", 4)
        DllCall("gdiplus\GdipSetCompositingQuality", "Ptr", graphics, "Int", 2)
        return DllCall(
            "gdiplus\GdipDrawImageRectRectI",
            "Ptr", graphics,
            "Ptr", srcImage,
            "Int", 0, "Int", 0, "Int", dstW, "Int", dstH,
            "Int", 0, "Int", 0, "Int", srcW, "Int", srcH,
            "Int", 2,
            "Ptr", imgAttr,
            "Ptr", 0,
            "Ptr", 0,
            "Int"
        ) = 0
    }

    _DrawClockOverlay(targetBits, w, h, dpiScale, isPortrait, timeText, dateText) {
        targetBmp := 0
        graphics := 0
        strFormat := 0
        timeFamily := 0
        textFamily := 0
        timeFont := 0
        dateFont := 0
        hintFont := 0

        try {
            if DllCall(
                "gdiplus\GdipCreateBitmapFromScan0",
                "Int", w, "Int", h, "Int", w * 4, "Int", 0x22009, "Ptr", targetBits,
                "Ptr*", &targetBmp, "Int"
            ) != 0
                return
            if DllCall("gdiplus\GdipGetImageGraphicsContext", "Ptr", targetBmp, "Ptr*", &graphics, "Int") != 0
                return

            DllCall("gdiplus\GdipSetSmoothingMode", "Ptr", graphics, "Int", 4)
            DllCall("gdiplus\GdipSetTextRenderingHint", "Ptr", graphics, "Int", 4) ; TextRenderingHintAntiAlias

            if DllCall("gdiplus\GdipCreateStringFormat", "Int", 0, "UShort", 0, "Ptr*", &strFormat, "Int") != 0
                return
            DllCall("gdiplus\GdipSetStringFormatAlign", "Ptr", strFormat, "Int", 1)     ; Center
            DllCall("gdiplus\GdipSetStringFormatLineAlign", "Ptr", strFormat, "Int", 1) ; Center

            timeFamily := this._CreateFontFamily(["Segoe UI Variable Display", "Segoe UI Light", "Segoe UI"])
            textFamily := this._CreateFontFamily(["Microsoft YaHei UI", "Segoe UI Variable Text", "Segoe UI"])
            if !timeFamily || !textFamily
                return

            ; 按逻辑宽、逻辑高与 DPI 联合缩放，自动适配小笔记本屏、4K 横屏与竖屏。
            logicalW := w / Max(1.0, dpiScale)
            logicalH := h / Max(1.0, dpiScale)
            fitScale := Min(1.0, logicalW / 960.0, logicalH / 640.0)
            scale := Max(0.65, dpiScale * fitScale)

            timeBase := this.showSeconds ? 94.0 : 118.0
            if isPortrait
                timeBase *= 0.86
            timeSize := Max(48.0, timeBase * scale)
            dateSize := Max(15.0, 21.0 * scale)
            hintSize := Max(11.0, 13.0 * scale)

            DllCall("gdiplus\GdipCreateFont", "Ptr", timeFamily, "Float", timeSize, "Int", 0, "Int", 2, "Ptr*", &timeFont, "Int")
            DllCall("gdiplus\GdipCreateFont", "Ptr", textFamily, "Float", dateSize, "Int", 0, "Int", 2, "Ptr*", &dateFont, "Int")
            if this.showHint
                DllCall("gdiplus\GdipCreateFont", "Ptr", textFamily, "Float", hintSize, "Int", 0, "Int", 2, "Ptr*", &hintFont, "Int")

            centerY := isPortrait ? h * 0.40 : h * 0.45
            timeBoxH := timeSize * 1.25
            dateBoxH := dateSize * 1.8
            sidePad := Max(24.0, w * 0.04)
            usableW := Float(w) - sidePad * 2
            shadowOffset := Max(2.0, 3.0 * scale)

            if timeFont {
                this._DrawShadowedText(
                    graphics, timeText, timeFont, strFormat,
                    sidePad, centerY - timeBoxH * 0.5, usableW, timeBoxH,
                    0xF5F6F8FC, 0x5A000000, shadowOffset
                )
            }

            if dateFont {
                dateY := centerY + timeBoxH * 0.56
                this._DrawShadowedText(
                    graphics, dateText, dateFont, strFormat,
                    sidePad, dateY, usableW, dateBoxH,
                    0xD8DCE4F2, 0x48000000, Max(1.5, 2.0 * scale)
                )
            }

            if hintFont && this.showHint {
                hintText := this._BuildHintText()
                if hintText != "" {
                    hintBoxH := hintSize * 2.0
                    hintY := h - Max(56.0, 74.0 * scale)
                    this._DrawShadowedText(
                        graphics, hintText, hintFont, strFormat,
                        sidePad, hintY, usableW, hintBoxH,
                        0x7ECAD6E8, 0x36000000, Max(1.0, 1.5 * scale)
                    )
                }
            }
        } finally {
            if hintFont
                DllCall("gdiplus\GdipDeleteFont", "Ptr", hintFont)
            if dateFont
                DllCall("gdiplus\GdipDeleteFont", "Ptr", dateFont)
            if timeFont
                DllCall("gdiplus\GdipDeleteFont", "Ptr", timeFont)
            if textFamily
                DllCall("gdiplus\GdipDeleteFontFamily", "Ptr", textFamily)
            if timeFamily
                DllCall("gdiplus\GdipDeleteFontFamily", "Ptr", timeFamily)
            if strFormat
                DllCall("gdiplus\GdipDeleteStringFormat", "Ptr", strFormat)
            if graphics
                DllCall("gdiplus\GdipDeleteGraphics", "Ptr", graphics)
            if targetBmp
                DllCall("gdiplus\GdipDisposeImage", "Ptr", targetBmp)
        }
    }

    _BuildHintText() {
        parts := []
        if this.exitHotkeyLabel != ""
            parts.Push(this.exitHotkeyLabel)
        if this.doubleClickExit
            parts.Push("双击")
        if parts.Length = 0
            return ""
        joined := ""
        for idx, part in parts
            joined .= (idx > 1 ? "  ·  " : "") part
        return joined " 退出"
    }

    _CreateFontFamily(names) {
        family := 0
        for name in names {
            if DllCall("gdiplus\GdipCreateFontFamilyFromName", "WStr", name, "Ptr", 0, "Ptr*", &family, "Int") = 0 && family
                return family
        }
        return 0
    }

    _DrawShadowedText(graphics, text, font, strFormat, x, y, w, h, colorArgb, shadowArgb, shadowOffset) {
        if this.textAlpha < 255 {
            colorArgb := (colorArgb & 0xFFFFFF) | (Round((colorArgb >> 24) * this.textAlpha / 255) << 24)
            shadowArgb := (shadowArgb & 0xFFFFFF) | (Round((shadowArgb >> 24) * this.textAlpha / 255) << 24)
        }
        shadowBrush := 0
        textBrush := 0
        try {
            if DllCall("gdiplus\GdipCreateSolidFill", "UInt", shadowArgb, "Ptr*", &shadowBrush, "Int") = 0 {
                rectShadow := Buffer(16, 0)
                NumPut("Float", x, rectShadow, 0)
                NumPut("Float", y + shadowOffset, rectShadow, 4)
                NumPut("Float", w, rectShadow, 8)
                NumPut("Float", h, rectShadow, 12)
                DllCall("gdiplus\GdipDrawString", "Ptr", graphics, "WStr", text, "Int", -1, "Ptr", font, "Ptr", rectShadow, "Ptr", strFormat, "Ptr", shadowBrush, "Int")
            }
            if DllCall("gdiplus\GdipCreateSolidFill", "UInt", colorArgb, "Ptr*", &textBrush, "Int") = 0 {
                rectMain := Buffer(16, 0)
                NumPut("Float", x, rectMain, 0)
                NumPut("Float", y, rectMain, 4)
                NumPut("Float", w, rectMain, 8)
                NumPut("Float", h, rectMain, 12)
                DllCall("gdiplus\GdipDrawString", "Ptr", graphics, "WStr", text, "Int", -1, "Ptr", font, "Ptr", rectMain, "Ptr", strFormat, "Ptr", textBrush, "Int")
            }
        } finally {
            if textBrush
                DllCall("gdiplus\GdipDeleteBrush", "Ptr", textBrush)
            if shadowBrush
                DllCall("gdiplus\GdipDeleteBrush", "Ptr", shadowBrush)
        }
    }

    _CommitLayeredFrame(entry) {
        prevDpiCtx := this._EnterPerMonitorDpiContext()
        screenDC := DllCall("user32\GetDC", "Ptr", 0, "Ptr")
        if !screenDC {
            this._LeaveDpiContext(prevDpiCtx)
            return
        }
        try {
            ptDst := Buffer(8, 0)
            NumPut("Int", entry.Left, ptDst, 0)
            NumPut("Int", entry.Top, ptDst, 4)

            sizeBuf := Buffer(8, 0)
            NumPut("Int", entry.Width, sizeBuf, 0)
            NumPut("Int", entry.Height, sizeBuf, 4)

            ptSrc := Buffer(8, 0)
            ; 背景从第一帧起完全不透明，淡入只作用于文字画刷。
            blend := 255 << 16

            DllCall(
                "user32\UpdateLayeredWindow",
                "Ptr", entry.Hwnd,
                "Ptr", screenDC,
                "Ptr", ptDst,
                "Ptr", sizeBuf,
                "Ptr", entry.RenderDC,
                "Ptr", ptSrc,
                "UInt", 0,
                "UInt*", &blend,
                "UInt", 2, ; ULW_ALPHA
                "Int"
            )
        } finally {
            DllCall("user32\ReleaseDC", "Ptr", 0, "Ptr", screenDC)
            this._LeaveDpiContext(prevDpiCtx)
        }
    }

    _OnFadeTick() {
        if !this.isOpen {
            SetTimer(this._fadeTimerFn, 0)
            return
        }
        elapsed := A_TickCount - this.fadeStartTick
        if elapsed >= this.fadeDurationMs {
            SetTimer(this._fadeTimerFn, 0)
            this.textAlpha := 255
        } else {
            progress := Min(1.0, elapsed / this.fadeDurationMs)
            eased := 1.0 - (1.0 - progress) ** 3
            this.textAlpha := Round(28 + (255 - 28) * eased)
            if this.textAlpha = 255
                SetTimer(this._fadeTimerFn, 0)
        }
        this._RenderClocks()
    }

    _OnClockTick() {
        if !this.isOpen
            return
        timeText := this._FormatTime()
        dateText := this._FormatDate()
        if timeText = this.lastTimeText && dateText = this.lastDateText
            return

        this.lastTimeText := timeText
        this.lastDateText := dateText
        this._RenderClocks()
    }

    _RenderClocks() {
        ; 保护正在写入的 DIB，避免 Esc 在绘制中途释放位图。
        prevCritical := Critical("On")
        try {
            for entry in this.screens {
                if !entry.ShowClock
                    continue
                if !entry.BgBuffer {
                    entry.BgBuffer := Buffer(entry.ByteSize)
                    DllCall("ntdll\RtlMoveMemory", "Ptr", entry.BgBuffer, "Ptr", entry.RenderBits, "UPtr", entry.ByteSize)
                } else {
                    DllCall("ntdll\RtlMoveMemory", "Ptr", entry.RenderBits, "Ptr", entry.BgBuffer, "UPtr", entry.ByteSize)
                }
                this._DrawClockOverlay(entry.RenderBits, entry.Width, entry.Height, entry.DpiScale, entry.IsPortrait,
                    this.lastTimeText, this.lastDateText)
                this._CommitLayeredFrame(entry)
            }
        } finally {
            Critical(prevCritical)
        }
    }

    _FormatTime() {
        return this.showSeconds
            ? Format("{}:{}:{}", A_Hour, A_Min, A_Sec)
            : Format("{}:{}", A_Hour, A_Min)
    }

    _FormatDate() {
        weekday := PrivacyBlurCurtain.WEEKDAYS[A_WDay]
        return Format("{:d}月{:d}日  ·  {}", Integer(A_MM), Integer(A_DD), weekday)
    }

    _OnLButtonDown(wParam, lParam, msg, hwnd) {
        if !this.isOpen || !this.hwndSet.Has(hwnd)
            return
        now := A_TickCount
        x := lParam & 0xFFFF
        y := (lParam >> 16) & 0xFFFF
        if x >= 0x8000
            x -= 0x10000
        if y >= 0x8000
            y -= 0x10000

        dblTime := DllCall("user32\GetDoubleClickTime", "UInt")
        if this.lastClickTick
            && (now - this.lastClickTick) <= dblTime
            && Abs(x - this.lastClickX) <= 16
            && Abs(y - this.lastClickY) <= 16 {
            this.lastClickTick := 0
            SetTimer(this._closeAsyncFn, -1)
            return 0
        }

        this.lastClickTick := now
        this.lastClickX := x
        this.lastClickY := y
        return 0
    }

    _OnSessionChange(wParam, lParam, msg, hwnd) {
        if this.isOpen && wParam = PrivacyBlurCurtain.WTS_SESSION_LOCK
            SetTimer(this._closeAsyncFn, -1)
    }

    _OnDisplayChange(wParam, lParam, msg, hwnd) {
        if this.isOpen
            SetTimer(this._closeAsyncFn, -1)
    }

    _OnDpiChanged(wParam, lParam, msg, hwnd) {
        if this.isOpen && this.hwndSet.Has(hwnd)
            SetTimer(this._closeAsyncFn, -1)
    }

    _OnPowerBroadcast(wParam, lParam, msg, hwnd) {
        if this.isOpen && (wParam = PrivacyBlurCurtain.PBT_APMSUSPEND || wParam = PrivacyBlurCurtain.PBT_APMRESUMEAUTOMATIC)
            SetTimer(this._closeAsyncFn, -1)
    }
}

IsPrivacyCurtainOpen(*) {
    global activePrivacyCurtain
    return IsObject(activePrivacyCurtain) && activePrivacyCurtain.isOpen
}

ClosePrivacyCurtain(*) {
    global activePrivacyCurtain
    if IsObject(activePrivacyCurtain)
        activePrivacyCurtain.Close()
}

TogglePrivacyCurtain(*) {
    global activePrivacyCurtain, PRIVACY_CURTAIN_ENABLED
    if !PRIVACY_CURTAIN_ENABLED
        return
    if !IsObject(activePrivacyCurtain)
        InitializePrivacyCurtain()
    if IsObject(activePrivacyCurtain)
        activePrivacyCurtain.Toggle()
}

NormalizePrivacyCurtainExitHotkey(rawKey) {
    cleaned := Trim(String(rawKey))
    if cleaned = ""
        return ""
    ; 单个普通键默认加 * 前缀，避免误按 Shift/CapsLock 时无法解除幕布；组合键保留原样。
    if !RegExMatch(cleaned, "[!^+#<>&*~$]")
        return "*" cleaned
    return cleaned
}

InitializePrivacyCurtain() {
    global activePrivacyCurtain
    global PRIVACY_CURTAIN_ENABLED, PRIVACY_CURTAIN_EXIT_HOTKEY
    global PRIVACY_CURTAIN_BLUR_RADIUS, PRIVACY_CURTAIN_DIM_ALPHA
    global PRIVACY_CURTAIN_CLOCK_MODE, PRIVACY_CURTAIN_SHOW_SECONDS
    global PRIVACY_CURTAIN_SHOW_HINT, PRIVACY_CURTAIN_DOUBLE_CLICK_EXIT
    global PRIVACY_CURTAIN_FADE_DURATION_MS

    if IsObject(activePrivacyCurtain) {
        try activePrivacyCurtain.Close(false)
        activePrivacyCurtain := 0
    }
    if !PRIVACY_CURTAIN_ENABLED
        return

    ; 只预热设备和着色器。显示拓扑变化后在下次打开时按新连接重建。
    OnMessage(PrivacyBlurCurtain.WM_DISPLAYCHANGE, ResetCurtainGpu)
    SetTimer(PrepareCurtainGpu, -500)

    exitKeyRaw := Trim(String(PRIVACY_CURTAIN_EXIT_HOTKEY))
    exitLabel := exitKeyRaw != "" ? FormatHotkeyLabel(exitKeyRaw) : ""

    activePrivacyCurtain := PrivacyBlurCurtain({
        BlurRadius: PRIVACY_CURTAIN_BLUR_RADIUS,
        DimAlpha: PRIVACY_CURTAIN_DIM_ALPHA,
        ClockMode: PRIVACY_CURTAIN_CLOCK_MODE,
        ShowSeconds: PRIVACY_CURTAIN_SHOW_SECONDS,
        ShowHint: PRIVACY_CURTAIN_SHOW_HINT,
        DoubleClickExit: PRIVACY_CURTAIN_DOUBLE_CLICK_EXIT,
        FadeDurationMs: PRIVACY_CURTAIN_FADE_DURATION_MS,
        ExitHotkeyLabel: exitLabel
    })

    ; 遮罩激活期间的上下文热键：解除键退出，屏蔽易拉起后台窗口的热键（始终放行系统 Win+L 真锁屏）。
    HotIf(IsPrivacyCurtainOpen)
    exitBinding := NormalizePrivacyCurtainExitHotkey(exitKeyRaw)
    if exitBinding != ""
        try Hotkey(exitBinding, ClosePrivacyCurtain)
    try Hotkey("!F4", ClosePrivacyCurtain)
    for blockedHotkey in ["!Tab", "!+Tab", "!``", "#Tab", "#d", "#e", "#r"]
        try Hotkey(blockedHotkey, (*) => "")
    HotIf()
}

PrepareCurtainGpu(*) {
    try CurtainGpu.Prepare()
}

ResetCurtainGpu(*) {
    CurtainGpu.Reset()
}

RegisterConfiguredHotkey("privacy_curtain", (*) => TogglePrivacyCurtain())
; 延迟到自动执行段末尾（包含 local_features.ahk）之后初始化，使两处配置覆盖均可生效。
SetTimer(InitializePrivacyCurtain, -1)
