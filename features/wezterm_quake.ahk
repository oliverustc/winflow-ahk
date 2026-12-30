#Requires AutoHotkey v2.0
#Include %A_ScriptDir%\config\apps.ahk
#Include %A_ScriptDir%\lib\hotkey_registry.ahk
#Include %A_ScriptDir%\features\app_switcher.ahk
#Include %A_ScriptDir%\lib\application_launch.ahk

; WezTerm Quake 下拉终端控制器：
; - 独立进程与独立 Win32 类名（--always-new-process --class），不与常规 WezTerm 热键串扰
; - Per-Monitor DPI v2 物理像素坐标系定位，支持异构 DPI 多屏与按屏缓存 DWM 隐形边框
; - 隐藏任务栏/Alt+Tab 入口（WS_EX_TOOLWINDOW），事件驱动失焦自动隐藏，跨虚拟桌面无缝呼出

global activeWezTermQuake := 0

class WezTermQuakeController {
    static LaunchTimeoutMs := 8000
    static DelayedCalibrateMs := 80

    Hwnd := 0
    Pid := 0
    PrevHwnd := 0
    IsShown := false
    IsLaunching := false
    IgnoreBlurUntil := 0
    InsetByMonitor := Map()
    CurrentMonitor := 0
    CurrentTarget := ""
    WinEventHook := 0
    WinEventCallback := 0
    BlurCheckFn := 0
    DelayedCalibrateFn := 0

    __New() {
        this.WinEventCallback := CallbackCreate(this._OnWinEvent.Bind(this), "", 7)
        this.BlurCheckFn := this._CheckFocusLoss.Bind(this)
        this.DelayedCalibrateFn := this._RunDelayedCalibration.Bind(this)
    }

    Toggle(*) {
        if this.IsLaunching
            return

        hwnd := this._ResolveExistingWindow()
        if hwnd {
            if this.IsShown && this._IsWindowVisible(hwnd) {
                fg := DllCall("user32\GetForegroundWindow", "Ptr")
                if !fg || fg = hwnd || this._IsSameProcessWindow(fg) {
                    this.Hide(true)
                    return
                }
            }
            this.Show(hwnd)
            return
        }

        this._LaunchAndShow()
    }

    Show(hwnd, anchorHwnd := 0) {
        global WEZTERM_QUAKE_FOCUS_GRACE_MS, WEZTERM_QUAKE_HIDE_ON_FOCUS_LOSS

        SetTimer(this.DelayedCalibrateFn, 0)
        SetTimer(this.BlurCheckFn, 0)

        fgBefore := anchorHwnd ? anchorHwnd : DllCall("user32\GetForegroundWindow", "Ptr")
        if fgBefore && fgBefore != hwnd && !this._IsSameProcessWindow(fgBefore)
            this.PrevHwnd := fgBefore

        this.Hwnd := hwnd
        try this.Pid := WinGetPID("ahk_id " hwnd)

        graceMs := Max(50, Min(1000, WEZTERM_QUAKE_FOCUS_GRACE_MS))
        prevDetect := DetectHiddenWindows(true)
        prevDpiCtx := this._EnterPerMonitorDpiContext()
        try {
            mon := this._GetTargetMonitorWorkArea(fgBefore, hwnd)
            this.CurrentMonitor := mon.HMon
            target := this._ComputeTargetRect(mon)
            this.CurrentTarget := target
            cachedInset := this._GetCachedInset(mon.HMon)

            this.IgnoreBlurUntil := A_TickCount + graceMs

            ; WS_EX_TOOLWINDOW 需在隐藏状态下修改才能立即刷新任务栏图标
            this._EnsureToolWindowStyle(hwnd)

            if this._IsWindowVisible(hwnd)
                WinHide("ahk_id " hwnd)

            this._EnsureWindowOnCurrentVirtualDesktop(hwnd)
            this._ApplyWindowRect(hwnd, target, cachedInset)

            WinShow("ahk_id " hwnd)
            this._EnsureWindowOnCurrentVirtualDesktop(hwnd)
            WinSetAlwaysOnTop(true, "ahk_id " hwnd)

            ; 窗口可见后在 Per-Monitor v2 物理像素坐标系下实测 DWM 边框并校准
            this._CalibrateVisibleRect(hwnd, mon.HMon, target)

            WinActivate("ahk_id " hwnd)
            try WinRedraw("ahk_id " hwnd)

            this.IsShown := true
            this.IgnoreBlurUntil := A_TickCount + graceMs

            if WEZTERM_QUAKE_HIDE_ON_FOCUS_LOSS {
                this._StartFocusHook()
                ; 保护期结束后补做一次失焦兜底检查，避免保护期内的真实点击失焦被吞掉
                SetTimer(this.BlurCheckFn, -(graceMs + 20))
            }

            ; 跨异构 DPI 屏时 WezTerm 可能异步处理 WM_DPICHANGED，稍后补做一次兜底校准
            SetTimer(this.DelayedCalibrateFn, -WezTermQuakeController.DelayedCalibrateMs)
        } finally {
            this._RestoreDpiContext(prevDpiCtx)
            DetectHiddenWindows(prevDetect)
        }
    }

    Hide(restorePreviousFocus := false) {
        this._StopFocusHook()
        SetTimer(this.BlurCheckFn, 0)
        SetTimer(this.DelayedCalibrateFn, 0)
        this.IsShown := false
        this.CurrentTarget := ""

        hwnd := this.Hwnd
        if hwnd && DllCall("user32\IsWindow", "Ptr", hwnd, "Int") {
            prevDetect := DetectHiddenWindows(true)
            try {
                if this._IsWindowVisible(hwnd)
                    WinHide("ahk_id " hwnd)
            } finally {
                DetectHiddenWindows(prevDetect)
            }
        }

        if restorePreviousFocus && this.PrevHwnd {
            prev := this.PrevHwnd
            this.PrevHwnd := 0
            if DllCall("user32\IsWindow", "Ptr", prev, "Int")
                && DllCall("user32\IsWindowVisible", "Ptr", prev, "Int") {
                try WinActivate("ahk_id " prev)
            }
        }
    }

    Cleanup(exitReason := "") {
        this._StopFocusHook()
        SetTimer(this.BlurCheckFn, 0)
        SetTimer(this.DelayedCalibrateFn, 0)
        if this.WinEventCallback {
            try CallbackFree(this.WinEventCallback)
            this.WinEventCallback := 0
        }

        ; Reload / Single 由新实例无缝接管；系统关机/注销时不做窗口恢复
        if exitReason != "Reload"
            && exitReason != "Single"
            && exitReason != "Logoff"
            && exitReason != "Shutdown" {
            this._RestoreNormalWindowForExit()
        }
    }

    _GetWindowClass() {
        global WEZTERM_QUAKE_WINDOW_CLASS
        cls := Trim(WEZTERM_QUAKE_WINDOW_CLASS)
        return cls != "" ? cls : "wezterm.quake"
    }

    _EnterPerMonitorDpiContext() {
        ; DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2 = -4
        ; 确保 GetMonitorInfoW / GetWindowRect / SetWindowPos 与 DWM 同处物理像素坐标系
        try return DllCall("user32\SetThreadDpiAwarenessContext", "Ptr", -4, "Ptr")
        return 0
    }

    _RestoreDpiContext(prevCtx) {
        if prevCtx
            try DllCall("user32\SetThreadDpiAwarenessContext", "Ptr", prevCtx, "Ptr")
    }

    _GetCachedInset(hMon) {
        if hMon && this.InsetByMonitor.Has(hMon)
            return this.InsetByMonitor[hMon]
        return {L: 0, T: 0, R: 0, B: 0}
    }

    _RunDelayedCalibration() {
        if !this.IsShown || !this.Hwnd || !IsObject(this.CurrentTarget)
            return
        if !DllCall("user32\IsWindow", "Ptr", this.Hwnd, "Int") || !this._IsWindowVisible(this.Hwnd)
            return

        prevDpiCtx := this._EnterPerMonitorDpiContext()
        try {
            this._CalibrateVisibleRect(this.Hwnd, this.CurrentMonitor, this.CurrentTarget)
            try WinRedraw("ahk_id " this.Hwnd)
        } finally {
            this._RestoreDpiContext(prevDpiCtx)
        }
    }

    _LaunchAndShow() {
        global wezterm
        exePath := ResolveLaunchExecutable(wezterm)
        if Trim(exePath) = "" || !FileExist(exePath) {
            MsgBox(
                "未找到 WezTerm 可执行文件，请检查 config/user_config.local.ahk 中的 `"wezterm`" 配置。",
                "WezTerm Quake 启动失败",
                "Iconx"
            )
            return
        }

        fgBefore := DllCall("user32\GetForegroundWindow", "Ptr")
        if fgBefore
            this.PrevHwnd := fgBefore

        windowClass := this._GetWindowClass()
        this.IsLaunching := true
        try {
            cmd := Format(
                '"{1}" start --always-new-process --class {2}',
                exePath,
                windowClass
            )
            if !RunApplication(cmd, "WezTerm Quake", "wezterm")
                return

            hwnd := 0
            deadline := A_TickCount + WezTermQuakeController.LaunchTimeoutMs
            prevDetect := DetectHiddenWindows(true)
            try {
                while A_TickCount < deadline {
                    hwnd := WinExist("ahk_class " windowClass)
                    if hwnd
                        break
                    Sleep 50
                }
            } finally {
                DetectHiddenWindows(prevDetect)
            }

            if !hwnd
                return

            ; 等窗口完成首帧初始化后再隐藏改样式定位，避免 DWM 帧信息未就绪
            Sleep 120
            this.Show(hwnd, fgBefore)
        } finally {
            this.IsLaunching := false
        }
    }

    _ResolveExistingWindow() {
        windowClass := this._GetWindowClass()
        prevDetect := DetectHiddenWindows(true)
        try {
            if this.Hwnd && DllCall("user32\IsWindow", "Ptr", this.Hwnd, "Int") {
                try {
                    if WinGetClass("ahk_id " this.Hwnd) = windowClass
                        return this.Hwnd
                }
            }
            hwnd := WinExist("ahk_class " windowClass)
            if hwnd {
                this.Hwnd := hwnd
                try this.Pid := WinGetPID("ahk_id " hwnd)
                return hwnd
            }
        } finally {
            DetectHiddenWindows(prevDetect)
        }
        this.Hwnd := 0
        this.Pid := 0
        this.IsShown := false
        return 0
    }

    _EnsureToolWindowStyle(hwnd) {
        exStyle := WinGetExStyle("ahk_id " hwnd)
        hasTool := (exStyle & 0x80) != 0
        hasApp := (exStyle & 0x40000) != 0
        if hasTool && !hasApp
            return

        if this._IsWindowVisible(hwnd)
            WinHide("ahk_id " hwnd)
        newExStyle := (exStyle | 0x80) & ~0x40000 ; +WS_EX_TOOLWINDOW -WS_EX_APPWINDOW
        WinSetExStyle(newExStyle, "ahk_id " hwnd)
    }

    _EnsureWindowOnCurrentVirtualDesktop(hwnd) {
        ; VD.MoveWindowToDesktopNum 内部的 _isValidWindow 会过滤隐藏窗口和 WS_EX_TOOLWINDOW，
        ; 且隐藏态 ToolWindow 通常没有 IApplicationView（WinShow 会自动落在当前桌面）。
        ; 这里直接通过底层视图接口检查：仅当窗口确实绑定了其他桌面的 IApplicationView 时才绕过过滤迁移。
        if !IsSet(VD)
            return true
        try {
            currentDesktop := VD.getCurrentDesktopNum()
            if currentDesktop <= 0
                return false

            pView := VD._dll_GetViewForHwnd(hwnd)
            if !pView
                return true

            viewDesktop := VD._desktopNum_from_pView(pView)
            if viewDesktop = currentDesktop
                return true

            ivd := VD._GetDesktops_Obj().GetAt(currentDesktop)
            if !ivd
                return false
            VD._dll_MoveViewToDesktop(pView, ivd)
            return VD._desktopNum_from_pView(pView) = currentDesktop
        } catch {
            return false
        }
    }

    _GetTargetMonitorWorkArea(activeHwnd, quakeHwnd) {
        hMon := 0
        if activeHwnd && activeHwnd != quakeHwnd && DllCall("user32\IsWindow", "Ptr", activeHwnd, "Int") {
            try cls := WinGetClass("ahk_id " activeHwnd)
            catch
                cls := ""
            ; 桌面和任务栏不代表具体工作屏，回退到鼠标所在屏
            if cls != "" && cls != "Progman" && cls != "WorkerW" && cls != "Shell_TrayWnd" && cls != "Shell_SecondaryTrayWnd" {
                hMon := DllCall("user32\MonitorFromWindow", "Ptr", activeHwnd, "UInt", 2, "Ptr") ; MONITOR_DEFAULTTONEAREST
            }
        }

        if !hMon {
            pt := Buffer(8, 0)
            if DllCall("user32\GetCursorPos", "Ptr", pt, "Int") {
                x := NumGet(pt, 0, "Int")
                y := NumGet(pt, 4, "Int")
                hMon := DllCall("user32\MonitorFromPoint", "Int64", (x & 0xFFFFFFFF) | (y << 32), "UInt", 2, "Ptr")
            }
        }

        if !hMon {
            hMon := DllCall("user32\MonitorFromPoint", "Int64", 0, "UInt", 1, "Ptr") ; MONITOR_DEFAULTTOPRIMARY
        }

        if hMon {
            mi := Buffer(40, 0)
            NumPut("UInt", 40, mi, 0)
            if DllCall("user32\GetMonitorInfoW", "Ptr", hMon, "Ptr", mi, "Int") {
                return {
                    HMon: hMon,
                    L: NumGet(mi, 20, "Int"),
                    T: NumGet(mi, 24, "Int"),
                    R: NumGet(mi, 28, "Int"),
                    B: NumGet(mi, 32, "Int")
                }
            }
        }

        MonitorGetWorkArea(MonitorGetPrimary(), &l, &t, &r, &b)
        return {HMon: hMon, L: l, T: t, R: r, B: b}
    }

    _ComputeTargetRect(mon) {
        global WEZTERM_QUAKE_WIDTH_PERCENT, WEZTERM_QUAKE_HEIGHT_PERCENT
        widthRatio := Max(30, Min(100, WEZTERM_QUAKE_WIDTH_PERCENT)) / 100.0
        heightRatio := Max(20, Min(95, WEZTERM_QUAKE_HEIGHT_PERCENT)) / 100.0

        mw := mon.R - mon.L
        mh := mon.B - mon.T
        w := Max(400, Round(mw * widthRatio))
        h := Max(240, Round(mh * heightRatio))
        x := mon.L + Round((mw - w) / 2)
        y := mon.T
        return {X: x, Y: y, W: w, H: h}
    }

    _ApplyWindowRect(hwnd, target, inset) {
        moveX := target.X - inset.L
        moveY := target.Y - inset.T
        moveW := target.W + inset.L + inset.R
        moveH := target.H + inset.T + inset.B
        ; HWND_TOPMOST (-1), SWP_NOACTIVATE (0x0010)
        DllCall(
            "user32\SetWindowPos",
            "Ptr", hwnd,
            "Ptr", -1,
            "Int", moveX,
            "Int", moveY,
            "Int", moveW,
            "Int", moveH,
            "UInt", 0x0010,
            "Int"
        )
    }

    _CalibrateVisibleRect(hwnd, hMon, target) {
        inset := this._MeasureDwmInset(hwnd)
        if inset && hMon
            this.InsetByMonitor[hMon] := inset

        activeInset := inset ? inset : this._GetCachedInset(hMon)
        dwm := this._GetDwmRect(hwnd)
        if !dwm
            return

        actualW := dwm.R - dwm.L
        actualH := dwm.B - dwm.T
        if Abs(dwm.L - target.X) > 2
            || Abs(dwm.T - target.Y) > 2
            || Abs(actualW - target.W) > 2
            || Abs(actualH - target.H) > 2 {
            this._ApplyWindowRect(hwnd, target, activeInset)
        }
    }

    _MeasureDwmInset(hwnd) {
        wr := this._GetWindowRect(hwnd)
        dr := this._GetDwmRect(hwnd)
        if !wr || !dr
            return ""

        insetL := dr.L - wr.L
        insetT := dr.T - wr.T
        insetR := wr.R - dr.R
        insetB := wr.B - dr.B

        ; 防御异常坐标系偏差：正常 DWM 隐形边框在 0~40px 范围内
        if insetL < 0 || insetL > 40
            || insetT < 0 || insetT > 40
            || insetR < 0 || insetR > 40
            || insetB < 0 || insetB > 40
            return ""

        return {L: insetL, T: insetT, R: insetR, B: insetB}
    }

    _GetWindowRect(hwnd) {
        rect := Buffer(16, 0)
        if !DllCall("user32\GetWindowRect", "Ptr", hwnd, "Ptr", rect, "Int")
            return ""
        return {
            L: NumGet(rect, 0, "Int"),
            T: NumGet(rect, 4, "Int"),
            R: NumGet(rect, 8, "Int"),
            B: NumGet(rect, 12, "Int")
        }
    }

    _GetDwmRect(hwnd) {
        rect := Buffer(16, 0)
        if DllCall("dwmapi\DwmGetWindowAttribute", "Ptr", hwnd, "UInt", 9, "Ptr", rect, "UInt", 16, "Int") != 0
            return ""
        return {
            L: NumGet(rect, 0, "Int"),
            T: NumGet(rect, 4, "Int"),
            R: NumGet(rect, 8, "Int"),
            B: NumGet(rect, 12, "Int")
        }
    }

    _StartFocusHook() {
        if this.WinEventHook || !this.WinEventCallback
            return
        ; EVENT_SYSTEM_FOREGROUND = 0x0003, WINEVENT_OUTOFCONTEXT = 0x0000
        this.WinEventHook := DllCall(
            "user32\SetWinEventHook",
            "UInt", 0x0003,
            "UInt", 0x0003,
            "Ptr", 0,
            "Ptr", this.WinEventCallback,
            "UInt", 0,
            "UInt", 0,
            "UInt", 0x0000,
            "Ptr"
        )
    }

    _StopFocusHook() {
        if this.WinEventHook {
            try DllCall("user32\UnhookWinEvent", "Ptr", this.WinEventHook)
            this.WinEventHook := 0
        }
    }

    _OnWinEvent(hHook, event, hwnd, idObject, idChild, dwEventThread, dwmsEventTime) {
        if !this.IsShown || hwnd = this.Hwnd
            return
        remaining := this.IgnoreBlurUntil - A_TickCount
        delay := remaining > 0 ? (remaining + 20) : 20
        SetTimer(this.BlurCheckFn, -delay)
    }

    _CheckFocusLoss() {
        if !this.IsShown || A_TickCount < this.IgnoreBlurUntil
            return
        if !this.Hwnd || !DllCall("user32\IsWindow", "Ptr", this.Hwnd, "Int") {
            this._StopFocusHook()
            this.IsShown := false
            return
        }

        fg := DllCall("user32\GetForegroundWindow", "Ptr")
        if !fg || fg = this.Hwnd
            return
        if this._IsSameProcessWindow(fg) || this._IsInputMethodWindow(fg)
            return

        this.Hide(false)
    }

    _IsSameProcessWindow(hwnd) {
        if !hwnd || !this.Pid
            return false
        try return WinGetPID("ahk_id " hwnd) = this.Pid
        return false
    }

    _IsInputMethodWindow(hwnd) {
        try {
            cls := WinGetClass("ahk_id " hwnd)
            if cls = "IME" || cls = "MSCTFIME UI"
                return true
            proc := StrLower(WinGetProcessName("ahk_id " hwnd))
            if proc = "textinputhost.exe"
                return true
        }
        return false
    }

    _IsWindowVisible(hwnd) {
        return hwnd && DllCall("user32\IsWindowVisible", "Ptr", hwnd, "Int") != 0
    }

    _RestoreNormalWindowForExit() {
        hwnd := this._ResolveExistingWindow()
        if !hwnd
            return

        prevDetect := DetectHiddenWindows(true)
        try {
            if this._IsWindowVisible(hwnd)
                WinHide("ahk_id " hwnd)
            exStyle := WinGetExStyle("ahk_id " hwnd)
            restoredExStyle := (exStyle & ~0x80) | 0x40000 ; -WS_EX_TOOLWINDOW +WS_EX_APPWINDOW
            WinSetExStyle(restoredExStyle, "ahk_id " hwnd)
            WinSetAlwaysOnTop(false, "ahk_id " hwnd)
            WinShow("ahk_id " hwnd)
        } finally {
            DetectHiddenWindows(prevDetect)
        }
    }
}

RegisterWezTermQuakeHotkey() {
    global WEZTERM_QUAKE_ENABLED, activeWezTermQuake
    if !WEZTERM_QUAKE_ENABLED
        return
    activeWezTermQuake := WezTermQuakeController()
    RegisterConfiguredHotkey("wezterm_quake", (*) => activeWezTermQuake.Toggle())
}

RegisterWezTermQuakeHotkey()
