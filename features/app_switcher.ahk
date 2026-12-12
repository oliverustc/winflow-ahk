#Requires AutoHotkey v2.0
#Include %A_ScriptDir%\lib\window_activation.ahk
#Include %A_ScriptDir%\lib\window_desktop.ahk
#Include %A_ScriptDir%\lib\switcher_appearance.ahk
#Include %A_ScriptDir%\lib\dwm_thumbnail.ahk
#Include %A_ScriptDir%\lib\switcher_window.ahk
#Include %A_ScriptDir%\lib\application_launch.ahk

ResolveLaunchExecutable(launchTarget) {
    if RegExMatch(launchTarget, "i)\.lnk$") {
        try {
            FileGetShortcut launchTarget, &executablePath
            return executablePath
        }
    }
    return launchTarget
}

IsWindowFromExecutable(hwnd, executablePath) {
    if !hwnd || executablePath = ""
        return false

    try {
        windowPath := ProcessGetPath(WinGetPID("ahk_id " hwnd))
        return windowPath != "" && StrLower(windowPath) = StrLower(executablePath)
    }
    return false
}

FindWindowByExecutable(executablePath) {
    if executablePath = ""
        return 0
    currentDesktop := 0
    try currentDesktop := VD.getCurrentDesktopNum()
    prevDetectHidden := DetectHiddenWindows(true)
    try {
        for hwnd in WinGetList() {
            if !IsBasicSwitcherWindowEligible(hwnd)
                continue
            if !IsSwitcherWindowCloakedEligible(hwnd, currentDesktop)
                continue
            if IsWindowFromExecutable(hwnd, executablePath)
                return hwnd
        }
    } finally {
        DetectHiddenWindows(prevDetectHidden)
    }
    return 0
}

; 前台时最小化，后台时激活，尚未运行时启动。
ToggleApp(launchTarget, applicationName := "应用", configKey := "") {
    executablePath := ResolveLaunchExecutable(launchTarget)
    activeHwnd := WinExist("A")

    if IsWindowFromExecutable(activeHwnd, executablePath) {
        WinMinimize "ahk_id " activeHwnd
        return
    }

    if hwnd := FindWindowByExecutable(executablePath) {
        prevDetectHidden := DetectHiddenWindows(true)
        try {
            window := CreateSwitcherWindowRecord(hwnd)
        } finally {
            DetectHiddenWindows(prevDetectHidden)
        }
        ActivateWindowRecord(window)
        return
    }

    RunApplication(launchTarget, applicationName, configKey)
}

CreateMultiWindowApp(name, launchTarget, newWindowArgs, configKey := "") {
    return {
        Name: name,
        LaunchTarget: launchTarget,
        ExecutablePath: ResolveLaunchExecutable(launchTarget),
        NewWindowArgs: newWindowArgs,
        ConfigKey: configKey
    }
}

GetAppWindows(appConfig) {
    appWindows := []
    if appConfig.ExecutablePath = ""
        return appWindows

    currentDesktop := 0
    try currentDesktop := VD.getCurrentDesktopNum()
    prevDetectHidden := DetectHiddenWindows(true)
    try {
        for hwnd in WinGetList() {
            if !IsBasicSwitcherWindowEligible(hwnd)
                continue
            if !IsSwitcherWindowCloakedEligible(hwnd, currentDesktop)
                continue
            if !IsWindowFromExecutable(hwnd, appConfig.ExecutablePath)
                continue

            try appWindows.Push(CreateSwitcherWindowRecord(hwnd))
        }
    } finally {
        DetectHiddenWindows(prevDetectHidden)
    }

    return appWindows
}

LaunchNewAppWindow(appConfig) {
    if appConfig.ExecutablePath = "" {
        RunApplication("", appConfig.Name, appConfig.ConfigKey)
        return
    }
    command := Format('"{1}"', appConfig.ExecutablePath)
    if appConfig.NewWindowArgs != ""
        command .= " " appConfig.NewWindowArgs
    RunApplication(command, appConfig.Name, appConfig.ConfigKey)
}

ActivateAppWindow(appWindow) {
    return ActivateWindowRecord(appWindow)
}

global activeAppWindowSwitcher := 0
class AppWindowSwitcher {
    __New(appConfig, appWindows) {
        this.AppConfig := appConfig
        this.AppWindows := appWindows
        this.SelectedIndex := 1
        this.PreviousSelectedIndex := 0
        this.Closed := false
        this.Cards := []
        this.Thumbnails := []
        this.CardOutlines := []
        this.SelectionOutline := 0
        this.FocusWatcher := ObjBindMethod(this, "CloseWhenFocusLost")
        this.FocusCheckReadyAt := 0
        this.RefreshTimer := 0
        this.PendingCloses := Map()
        this.CloseWatcher := ObjBindMethod(this, "WatchPendingCloses")
        this.Theme := GetWindowSwitcherTheme()

        count := appWindows.Length
        this.Columns := count <= 3 ? count : 3
        this.Rows := Ceil(count / this.Columns)
        this.CardWidth := 280
        this.CardFooterHeight := 58
        this.CardGap := 14
        availablePreviewHeight := Floor(
            (A_ScreenHeight - 250 - (this.Rows - 1) * this.CardGap)
                / this.Rows
        ) - this.CardFooterHeight
        this.PreviewHeight := Min(158, Max(72, availablePreviewHeight))
        this.CardHeight := this.PreviewHeight + this.CardFooterHeight
        gridWidth := this.Columns * this.CardWidth
            + (this.Columns - 1) * this.CardGap
        this.ContentWidth := Max(520, gridWidth)
        this.WindowWidth := this.ContentWidth + 56

        this.Window := Gui(
            "+AlwaysOnTop -Caption +ToolWindow",
            appConfig.Name " · 窗口选择器"
        )
        this.Window.BackColor := GetWindowSwitcherBackColor(this.Theme)
        this.Window.MarginX := 28
        this.Window.MarginY := 22
        this.Window.OnEvent("Close", ObjBindMethod(this, "Close"))
        this.Window.OnEvent("Escape", ObjBindMethod(this, "Close"))

        try this.Window.AddPicture(
            "x28 y22 w30 h30 Icon1 BackgroundTrans",
            appConfig.ExecutablePath
        )

        this.Window.SetFont(
            "s16 Bold c" this.Theme.Header,
            "Segoe UI Variable Display"
        )
        this.Window.AddText("x70 y20 h34 0x200 BackgroundTrans", appConfig.Name)

        this.Window.SetFont(
            "s9 Norm c" this.Theme.Secondary,
            "Segoe UI Variable Text"
        )
        this.Window.AddText(
            "x70 y51 h20 0x200 BackgroundTrans",
            count " 个窗口"
        )

        this.CardAreaY := 84
        this.BuildCards(28, this.CardAreaY)

        footerY := this.CardAreaY + this.Rows * this.CardHeight
            + (this.Rows - 1) * this.CardGap + 18

        this.Window.SetFont(
            "s9 Norm c" this.Theme.Hint,
            "Segoe UI Variable Text"
        )
        this.Window.AddText(
            "x28 y" footerY " w" this.ContentWidth " h24 Center 0x200"
                " BackgroundTrans",
            "← → ↑ ↓ / H J K L  选择     1–9  直达     Enter  打开"
                "     Q  关闭     N  新建     Esc  取消"
        )

        this.WindowHeight := footerY + 48
    }

    BuildCards(areaX, areaY) {
        gridWidth := this.Columns * this.CardWidth
            + (this.Columns - 1) * this.CardGap
        gridX := areaX + Floor((this.ContentWidth - gridWidth) / 2)

        for index, appWindow in this.AppWindows {
            column := Mod(index - 1, this.Columns)
            row := Floor((index - 1) / this.Columns)
            cardX := gridX + column * (this.CardWidth + this.CardGap)
            cardY := areaY + row * (this.CardHeight + this.CardGap)
            card := this.CreateCard(
                index,
                appWindow,
                cardX,
                cardY
            )
            this.Cards.Push(card)
        }
    }

    CreateCard(index, appWindow, x, y) {
        width := this.CardWidth
        previewHeight := this.PreviewHeight
        footerY := y + previewHeight
        footerBackground := this.Theme.Footer

        placeholderControl := this.Window.AddText(
            "x" (x + 3) " y" (y + 3) " w" (width - 6)
                " h" (previewHeight - 6) " Center 0x200 Background"
                this.Theme.Preview,
            "正在载入窗口预览…"
        )
        placeholderControl.SetFont(
            "s9 Norm c" this.Theme.PlaceholderText,
            "Segoe UI Variable Text"
        )

        ; 透明命中区域让实时 DWM 缩略图仍可单击和双击。
        hitControl := this.Window.AddText(
            "x" (x + 3) " y" (y + 3) " w" (width - 6)
                " h" (previewHeight - 6) " BackgroundTrans",
            ""
        )

        footerFill := this.Window.AddText(
            "x" (x + 3) " y" footerY " w" (width - 6)
                " h" this.CardFooterHeight " Background" footerBackground
        )

        this.Window.SetFont(
            "s11 Bold c" this.Theme.IndexText,
            "Segoe UI Variable Text"
        )
        indexControl := this.Window.AddText(
            "x" (x + 10) " y" (footerY + 10)
                " w30 h30 Center 0x200 Background" this.Theme.Index,
            index
        )

        contentX := x + 50
        contentWidth := width - 60
        this.Window.SetFont(
            "s10 Bold c" this.Theme.Title,
            "Segoe UI Variable Text"
        )
        titleControl := this.Window.AddText(
            "x" contentX " y" (footerY + 5) " w" contentWidth
                " h27 0x200 0x4000 Background" footerBackground,
            appWindow.Title
        )

        this.Window.SetFont(
            "s8 Norm c" this.Theme.Meta,
            "Segoe UI Variable Text"
        )
        metaControl := this.Window.AddText(
            "x" contentX " y" (footerY + 31) " w" contentWidth
                " h22 0x200 Background" footerBackground,
            appWindow.DesktopLabel "   ·   " appWindow.State
        )

        SetRoundedControl(placeholderControl.Hwnd, 10)
        SetRoundedControl(hitControl.Hwnd, 10)
        SetRoundedControl(footerFill.Hwnd, 10)
        SetRoundedControl(indexControl.Hwnd, 7)

        clickableControls := [
            hitControl,
            indexControl,
            titleControl,
            metaControl,
            footerFill
        ]
        for control in clickableControls {
            control.OnEvent("Click", ObjBindMethod(this, "OnCardClick", index))
            control.OnEvent(
                "DoubleClick",
                ObjBindMethod(this, "OnCardDoubleClick", index)
            )
        }

        controls := [
            placeholderControl,
            hitControl,
            footerFill,
            indexControl,
            titleControl,
            metaControl
        ]
        return {
            Controls: controls,
            X: x,
            Y: y,
            PreviewX: x + 3,
            PreviewY: y + 3,
            PreviewWidth: width - 6,
            PreviewHeight: previewHeight - 6,
            Placeholder: placeholderControl,
            Footer: footerFill,
            Index: indexControl,
            Title: titleControl,
            Meta: metaControl
        }
    }

    OnCardClick(index, *) {
        this.Select(index)
    }

    OnCardDoubleClick(index, *) {
        this.Select(index)
        this.ActivateSelected()
    }

    Show() {
        global GLOBAL_SWITCHER_ANIMATION_DURATION_MS
        this.Window.Show(
            "w" this.WindowWidth " h" this.WindowHeight " Center"
        )
        ApplyWindowSwitcherBackdrop(this.Window.Hwnd, this.Theme.IsDark)
        StartWindowFadeIn(this.Window.Hwnd, Min(75, GLOBAL_SWITCHER_ANIMATION_DURATION_MS), this.Theme.IsDark)
        this.CreateCardOutlines()
        this.CreateSelectionOutline()
        this.RegisterThumbnails()
        WinRedraw "ahk_id " this.Window.Hwnd
        this.Select(1)
        ; 等待 Show/Overlay 初始化稳定后再监视，避免刚显示时误判焦点。
        this.FocusCheckReadyAt := A_TickCount + 250
        SetTimer this.FocusWatcher, 100
    }

    CloseWhenFocusLost() {
        if this.Closed {
            if this.FocusWatcher
                SetTimer this.FocusWatcher, 0
            return
        }
        if A_TickCount < this.FocusCheckReadyAt
            return

        activeHwnd := WinExist("A")
        if !this.IsOwnedWindow(activeHwnd)
            this.Close()
    }

    IsOwnedWindow(hwnd) {
        if !hwnd
            return false
        if IsObject(this.Window) && hwnd = this.Window.Hwnd
            return true
        if IsObject(this.SelectionOutline) && hwnd = this.SelectionOutline.Hwnd
            return true
        for outline in this.CardOutlines {
            if IsObject(outline) && hwnd = outline.Hwnd
                return true
        }
        return false
    }

    CreateCardOutlines() {
        dpi := DllCall("user32\GetDpiForWindow", "Ptr", this.Window.Hwnd, "UInt")
        scale := dpi > 0 ? dpi / 96 : 1
        for card in this.Cards {
            outline := CreateFluentOutlineWindow(this.Window.Hwnd)
            RenderFluentOutline(
                outline.Hwnd,
                this.CardWidth,
                this.CardHeight,
                this.Theme.Border,
                1.25,
                11,
                0,
                0xA0,
                scale
            )
            this.PositionOutline(outline, card)
            this.CardOutlines.Push(outline)
        }
    }

    CreateSelectionOutline() {
        dpi := DllCall("user32\GetDpiForWindow", "Ptr", this.Window.Hwnd, "UInt")
        scale := dpi > 0 ? dpi / 96 : 1
        this.SelectionOutline := CreateFluentOutlineWindow(this.Window.Hwnd)
        RenderFluentOutline(
            this.SelectionOutline.Hwnd,
            this.CardWidth,
            this.CardHeight,
            this.Theme.Accent,
            2.4,
            11,
            0x0C,
            0xF0,
            scale
        )
    }

    ShowSelectionOutline(card) {
        if !IsObject(this.SelectionOutline)
            return

        this.PositionOutline(this.SelectionOutline, card)
    }

    PositionOutline(outline, card) {
        try {
            WinGetClientPos(
                &clientX,
                &clientY,
                &clientWidth,
                &clientHeight,
                "ahk_id " this.Window.Hwnd
            )
            dpi := DllCall(
                "user32\GetDpiForWindow",
                "Ptr", this.Window.Hwnd,
                "UInt"
            )
            scale := dpi > 0 ? dpi / 96 : 1
            PositionFluentOutline(
                outline.Hwnd,
                clientX + Round(card.X * scale),
                clientY + Round(card.Y * scale),
                true
            )
        }
    }

    RegisterThumbnails() {
        for index, card in this.Cards {
            appWindow := this.AppWindows[index]
            if appWindow.State = "已最小化" {
                card.Placeholder.Text := "窗口已最小化  ·  Enter 恢复"
                continue
            }

            thumbnail := this.RegisterThumbnail(card, appWindow.Hwnd)
            if thumbnail {
                this.Thumbnails.Push(thumbnail)
                card.Placeholder.Visible := false
            } else {
                card.Placeholder.Text := "窗口预览不可用"
            }
        }
    }

    RegisterThumbnail(card, sourceHwnd) {
        return RegisterDwmThumbnail(
            this.Window.Hwnd,
            sourceHwnd,
            card.PreviewX + 4,
            card.PreviewY + 4,
            card.PreviewWidth - 8,
            card.PreviewHeight - 8
        )
    }

    UnregisterThumbnails() {
        UnregisterDwmThumbnails(this.Thumbnails)
        this.Thumbnails := []
    }


    Select(index) {
        count := this.AppWindows.Length
        if count = 0
            return

        while index < 1
            index += count
        while index > count
            index -= count

        prevIndex := this.PreviousSelectedIndex
        this.SelectedIndex := index
        this.PreviousSelectedIndex := index
        if prevIndex >= 1 && prevIndex <= count && prevIndex != index
            this.StyleCard(this.Cards[prevIndex], false)
        this.StyleCard(this.Cards[index], true)
        this.ShowSelectionOutline(this.Cards[index])
    }

    StyleCard(card, selected) {
        footerBackground := selected
            ? this.Theme.SelectedFooter
            : this.Theme.Footer
        indexBackground := this.Theme.Index
        indexColor := selected ? this.Theme.Accent : this.Theme.IndexText
        titleColor := this.Theme.Title
        metaColor := this.Theme.Meta

        card.Footer.Opt("Background" footerBackground)
        card.Index.Opt("Background" indexBackground)
        card.Title.Opt("Background" footerBackground)
        card.Meta.Opt("Background" footerBackground)
        card.Index.SetFont("c" indexColor)
        card.Title.SetFont("c" titleColor)
        card.Meta.SetFont("c" metaColor)

        for control in [card.Footer, card.Index, card.Title, card.Meta]
            WinRedraw "ahk_id " control.Hwnd
    }

    Move(delta) {
        this.Select(this.SelectedIndex + delta)
    }

    MoveVertical(delta) {
        count := this.AppWindows.Length
        if count = 0
            return
        if this.Rows <= 1 {
            this.Move(delta)
            return
        }
        target := this.SelectedIndex + delta * this.Columns
        if target < 1 {
            col := Mod(this.SelectedIndex - 1, this.Columns)
            lastRowStart := (this.Rows - 1) * this.Columns + 1
            target := Min(count, lastRowStart + col)
        } else if target > count {
            col := Mod(this.SelectedIndex - 1, this.Columns)
            target := Min(count, col + 1)
        }
        this.Select(target)
    }

    MoveToBoundary(toEnd := false) {
        count := this.AppWindows.Length
        if count = 0
            return
        this.Select(toEnd ? count : 1)
    }

    SelectNumber(index) {
        if index > this.AppWindows.Length
            return
        this.Select(index)
        this.ActivateSelected()
    }

    CloseSelectedWindow() {
        if this.Closed || this.SelectedIndex > this.AppWindows.Length
            return

        appWindow := this.AppWindows[this.SelectedIndex]
        if this.PendingCloses.Has(appWindow.Hwnd)
            && A_TickCount - this.PendingCloses[appWindow.Hwnd] < 1000
            return
        if !DllCall("user32\PostMessageW", "Ptr", appWindow.Hwnd, "UInt", 0x10, "Ptr", 0, "Ptr", 0, "Int") {
            errorCode := A_LastError
            message := errorCode = 5
                ? "系统拒绝关闭请求。请以管理员权限运行脚本后重试。"
                : "关闭请求失败。窗口可能已关闭，或应用无法响应。"
            TrayTip message, this.AppConfig.Name " · 窗口选择器", 2
            return
        }
        this.PendingCloses[appWindow.Hwnd] := A_TickCount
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
        done := []
        for hwnd, startedAt in this.PendingCloses {
            if !DllCall("user32\IsWindow", "Ptr", hwnd, "Int") {
                closedAny := true
                done.Push(hwnd)
            } else if A_TickCount - startedAt >= 3000 {
                done.Push(hwnd)
            }
        }
        for hwnd in done
            this.PendingCloses.Delete(hwnd)
        if !this.PendingCloses.Count && this.CloseWatcher
            SetTimer this.CloseWatcher, 0
        if closedAny
            this.Refresh()
    }

    ActivateSelected(*) {
        if this.SelectedIndex > this.AppWindows.Length
            return

        appWindow := this.AppWindows[this.SelectedIndex]
        if !DllCall("user32\IsWindow", "Ptr", appWindow.Hwnd, "Int") {
            this.Refresh()
            return
        }

        this.Close()
        ActivateAppWindow(appWindow)
    }

    CreateNewWindow(*) {
        appConfig := this.AppConfig
        this.Close()
        LaunchNewAppWindow(appConfig)
    }

    Refresh() {
        global activeAppWindowSwitcher
        appConfig := this.AppConfig
        appWindows := GetAppWindows(appConfig)
        this.Close()

        if appWindows.Length = 0
            return

        activeAppWindowSwitcher := AppWindowSwitcher(appConfig, appWindows)
        activeAppWindowSwitcher.Show()
    }

    Close(*) {
        global activeAppWindowSwitcher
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
        this.UnregisterThumbnails()
        if IsObject(this.SelectionOutline)
            try this.SelectionOutline.Destroy()
        this.SelectionOutline := 0
        for outline in this.CardOutlines
            try outline.Destroy()
        this.CardOutlines := []
        if IsObject(activeAppWindowSwitcher)
            && activeAppWindowSwitcher = this
            activeAppWindowSwitcher := 0
        if IsObject(this.Window)
            try this.Window.Destroy()
        this.Window := 0
    }
}

ShowAppWindowSwitcher(appConfig) {
    global activeAppWindowSwitcher, activeGlobalAppSwitcher, activeVirtualDesktopPanel

    if IsSet(activeGlobalAppSwitcher)
        && IsObject(activeGlobalAppSwitcher)
        && !activeGlobalAppSwitcher.Closed
        activeGlobalAppSwitcher.Close()
    if IsSet(activeVirtualDesktopPanel)
        && IsObject(activeVirtualDesktopPanel)
        && !activeVirtualDesktopPanel.Closed
        activeVirtualDesktopPanel.Close()
    if IsSet(CloseHotkeyCheatsheetIfOpen)
        CloseHotkeyCheatsheetIfOpen(false)

    if IsObject(activeAppWindowSwitcher) && !activeAppWindowSwitcher.Closed {
        if activeAppWindowSwitcher.AppConfig.ExecutablePath = appConfig.ExecutablePath {
            activeAppWindowSwitcher.Move(1)
            return
        }
        activeAppWindowSwitcher.Close()
    }

    appWindows := GetAppWindows(appConfig)
    if appWindows.Length = 0 {
        RunApplication(appConfig.LaunchTarget, appConfig.Name, appConfig.ConfigKey)
        return
    }

    activeAppWindowSwitcher := AppWindowSwitcher(appConfig, appWindows)
    activeAppWindowSwitcher.Show()
}

IsAppWindowSwitcherOpen() {
    global activeAppWindowSwitcher
    return IsObject(activeAppWindowSwitcher) && !activeAppWindowSwitcher.Closed
}

IsAppWindowSwitcherFocused() {
    global activeAppWindowSwitcher
    return IsAppWindowSwitcherOpen()
        && activeAppWindowSwitcher.IsOwnedWindow(WinExist("A"))
}

MoveAppWindowSwitcher(delta) {
    global activeAppWindowSwitcher
    if IsAppWindowSwitcherOpen()
        activeAppWindowSwitcher.Move(delta)
}

MoveAppWindowSwitcherVertical(delta) {
    global activeAppWindowSwitcher
    if IsAppWindowSwitcherOpen()
        activeAppWindowSwitcher.MoveVertical(delta)
}

MoveAppWindowSwitcherBoundary(toEnd := false) {
    global activeAppWindowSwitcher
    if IsAppWindowSwitcherOpen()
        activeAppWindowSwitcher.MoveToBoundary(toEnd)
}

CloseAppWindowSwitcherWindow() {
    global activeAppWindowSwitcher
    if IsAppWindowSwitcherOpen()
        activeAppWindowSwitcher.CloseSelectedWindow()
    KeyWait "q"
}

ActivateAppWindowSwitcher() {
    global activeAppWindowSwitcher
    if IsAppWindowSwitcherOpen()
        activeAppWindowSwitcher.ActivateSelected()
}

CreateNewFromAppWindowSwitcher() {
    global activeAppWindowSwitcher
    if IsAppWindowSwitcherOpen()
        activeAppWindowSwitcher.CreateNewWindow()
}

CloseAppWindowSwitcher() {
    global activeAppWindowSwitcher
    if IsAppWindowSwitcherOpen()
        activeAppWindowSwitcher.Close()
}

SelectAppWindowSwitcherNumber(index) {
    global activeAppWindowSwitcher
    if IsAppWindowSwitcherOpen()
        activeAppWindowSwitcher.SelectNumber(index)
}
