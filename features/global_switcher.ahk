#Requires AutoHotkey v2.0
#Include %A_ScriptDir%\config\user_config.ahk
#Include %A_ScriptDir%\lib\window_activation.ahk
#Include %A_ScriptDir%\lib\window_desktop.ahk
#Include %A_ScriptDir%\lib\switcher_appearance.ahk
#Include %A_ScriptDir%\lib\dwm_thumbnail.ahk
#Include %A_ScriptDir%\lib\global_switcher_resources.ahk

global activeGlobalAppSwitcher := 0

IsGlobalAppSwitcherEnabled(*) {
    global GLOBAL_APP_SWITCHER_ENABLED
    return GLOBAL_APP_SWITCHER_ENABLED
}
IsGlobalAppSwitcherOpen() {
    global activeGlobalAppSwitcher
    return IsObject(activeGlobalAppSwitcher)
        && !activeGlobalAppSwitcher.Closed
}

ActivateGlobalSwitcherWindow(window) {
    return ActivateWindowRecord(window)
}

class GlobalAppSwitcher {
    __New(apps, originHwnd, direction := 1) {
        this.Apps := apps
        this.OriginHwnd := originHwnd
        this.SelectedAppIndex := this.GetInitialIndex(direction)
        this.SelectedWindowIndex := 1
        this.Closed := false
        this.PreviewOpen := false
        this.FocusLayer := "previews"
        this.Pinned := false
        this.ReleaseArmed := true
        this.PreviewColumns := 1
        this.PreviewRows := 1
        this.SelectionAnimation := {Initialized: false, Active: false}
        this.PreviewAnimation := {Initialized: false, Active: false}
        this.SelectionAnimation.Timer := ObjBindMethod(
            this,
            "AnimateOutline",
            this.SelectionAnimation
        )
        this.PreviewAnimation.Timer := ObjBindMethod(
            this,
            "AnimateOutline",
            this.PreviewAnimation
        )
        this.IconSize := 50
        this.ItemWidth := 76
        this.ItemHeight := 70
        this.Padding := 12
        this.IconControls := []
        this.BadgeControls := []
        this.IconHandles := []
        this.Thumbnails := []
        this.PreviewCards := []
        this.SelectionOutline := 0
        this.PreviewOutline := 0
        this.PreviewGui := 0
        this.LeftOverflowControl := 0
        this.RightOverflowControl := 0
        this.FocusWatcher := ObjBindMethod(this, "WatchFocus")
        this.ReleaseWatcher := ObjBindMethod(this, "WatchAltRelease")
        this.FocusCheckReadyAt := 0
        this.Theme := GetWindowSwitcherTheme()
        ; 多显示器缩放比例不一致时固定使用主显示器，避免 GUI DPI 上下文、
        ; 工作区物理坐标和独立选中框之间发生二次换算或累计偏移。
        primaryDisplay := GlobalSwitcherGetPrimaryDisplay()
        this.WorkArea := primaryDisplay.WorkArea
        this.DpiScale := primaryDisplay.DpiScale
        this.BuildMainGui()
    }

    GetInitialIndex(direction) {
        if this.Apps.Length <= 1
            return 1
        return direction > 0 ? 2 : this.Apps.Length
    }

    BuildMainGui() {
        global GLOBAL_SWITCHER_VISIBLE_APP_COUNT
        configuredCount := Max(1, Round(GLOBAL_SWITCHER_VISIBLE_APP_COUNT))
        visibleCount := Min(this.Apps.Length, configuredCount)
        if !this.HasOwnProp("VisibleStart")
            this.VisibleStart := 1
        this.VisibleStart := Max(
            1,
            Min(this.VisibleStart, this.Apps.Length - visibleCount + 1)
        )
        this.VisibleCount := visibleCount
        this.HasPreviousApps := this.VisibleStart > 1
        this.HasNextApps := this.VisibleStart + visibleCount - 1 < this.Apps.Length
        this.OverflowWidth := Round(this.ItemWidth / 2)
        this.IconAreaOffset := this.HasPreviousApps ? this.OverflowWidth : 0
        this.MainWidth := this.Padding * 2 + visibleCount * this.ItemWidth
            + (this.HasPreviousApps ? this.OverflowWidth : 0)
            + (this.HasNextApps ? this.OverflowWidth : 0)
        this.MainHeight := this.Padding * 2 + this.ItemHeight

        this.Window := Gui(
            "+AlwaysOnTop -Caption +ToolWindow",
            "全局应用切换器"
        )
        this.Window.BackColor := this.Theme.Window
        this.Window.MarginX := 0
        this.Window.MarginY := 0
        this.Window.OnEvent("Escape", ObjBindMethod(this, "Cancel"))
        this.BuildVisibleIcons()
        this.BuildOverflowIndicators()
    }

    BuildVisibleIcons() {
        Loop this.VisibleCount {
            index := A_Index
            appIndex := this.VisibleStart + index - 1
            app := this.Apps[appIndex]
            x := this.Padding + this.IconAreaOffset
                + (index - 1) * this.ItemWidth
            y := this.Padding + 5

            icon := this.AddAppIcon(app, x + 13, y)
            this.IconControls.Push(icon)

            if app.Windows.Length > 1 {
                badge := this.Window.AddText(
                    "x" (x + 48) " y" (y + 38)
                        " w22 h22 Center 0x200 Background" this.Theme.Window,
                    app.Windows.Length
                )
                badge.SetFont(
                    "s8 Bold c" this.Theme.Header,
                    "Segoe UI Variable Text"
                )
                SetRoundedControl(badge.Hwnd, 11)
                this.BadgeControls.Push(badge)
            } else {
                this.BadgeControls.Push(0)
            }
        }
    }

    BuildOverflowIndicators() {
        if this.HasPreviousApps {
            this.LeftOverflowControl := this.AddOverflowIndicator(
                this.Padding,
                "〈"
            )
        }
        if this.HasNextApps {
            x := this.Padding + this.IconAreaOffset
                + this.VisibleCount * this.ItemWidth
            this.RightOverflowControl := this.AddOverflowIndicator(x, "〉")
        }
    }

    AddOverflowIndicator(x, symbol) {
        control := this.Window.AddText(
            "x" x " y" (this.Padding - 9) " w" this.OverflowWidth
                " h" (this.ItemHeight + 4) " Center 0x200 Background" this.Theme.Window,
            symbol
        )
        control.SetFont("s40 Norm c" this.Theme.Header, "Segoe UI Symbol")
        return control
    }

    AddAppIcon(app, x, y) {
        ; LoadPicture 的尺寸是物理像素，而 Gui 控件尺寸会按 DPI 自动缩放。
        ; 直接加载逻辑尺寸会在高 DPI 屏幕上被二次放大而发虚。
        sourceSize := Max(32, Round(this.IconSize * this.DpiScale))
        iconHandle := GlobalSwitcherGetIcon(app.ProcessPath, sourceSize)
        if iconHandle {
            try return this.Window.AddPicture(
                "x" x " y" y " w" this.IconSize " h" this.IconSize,
                "HICON:*" iconHandle
            )
        }

        fallback := this.Window.AddText(
            "x" x " y" y " w" this.IconSize " h" this.IconSize
                " Center 0x200 Background" this.Theme.Footer,
            StrUpper(SubStr(app.Name, 1, 1))
        )
        fallback.SetFont("s20 Bold c" this.Theme.Header, "Segoe UI Variable Text")
        SetRoundedControl(fallback.Hwnd, 10)
        return fallback
    }

    Show() {
        physicalWidth := Round(this.MainWidth * this.DpiScale)
        physicalHeight := Round(this.MainHeight * this.DpiScale)
        centerX := this.WorkArea.Left
            + Floor((this.WorkArea.Right - this.WorkArea.Left - physicalWidth) / 2)
        centerY := this.WorkArea.Top
            + Floor((this.WorkArea.Bottom - this.WorkArea.Top - physicalHeight) / 2)
            - Round(80 * this.DpiScale)
        this.MainX := centerX
        this.MainY := Max(this.WorkArea.Top + 20, centerY)

        this.Window.Show(
            "x" this.MainX " y" this.MainY
                " w" this.MainWidth " h" this.MainHeight
        )
        ApplyWindowSwitcherBackdrop(this.Window.Hwnd, this.Theme.IsDark)
        SetRoundedControl(this.Window.Hwnd, 13)
        this.CreateSelectionOutline()
        this.UpdateSelection()
        ; 选中应用时立即展示它的全部窗口，无需再按一次辅助快捷键。
        this.ShowPreviews()
        this.UpdateFocusVisuals()

        this.FocusCheckReadyAt := A_TickCount + 350
        SetTimer this.FocusWatcher, 100
        SetTimer this.ReleaseWatcher, 25
    }

    CreateSelectionOutline() {
        this.SelectionOutline := Gui(
            "+AlwaysOnTop -Caption +ToolWindow +E0x08000000 +Owner"
                this.Window.Hwnd
        )
        this.SelectionOutline.BackColor := this.Theme.Accent
        this.SelectionOutline.Show("Hide w68 h68")
        SetRoundedWindowBorder(this.SelectionOutline.Hwnd, 3, 12)
    }

    Move(direction) {
        if this.Closed || this.Apps.Length = 0
            return

        next := this.SelectedAppIndex + direction
        while next < 1
            next += this.Apps.Length
        while next > this.Apps.Length
            next -= this.Apps.Length
        this.SelectedAppIndex := next
        this.SelectedWindowIndex := 1
        this.FocusLayer := "previews"

        if !this.EnsureSelectedIconVisible()
            return
        this.UpdateSelection()
        if this.PreviewOpen
            this.ShowPreviews(true)
        this.UpdateFocusVisuals()
    }

    SelectAppIndex(index) {
        if this.Closed || index < 1 || index > this.Apps.Length
            return
        this.SelectedAppIndex := index
        this.SelectedWindowIndex := 1
        this.FocusLayer := "previews"
        if !this.EnsureSelectedIconVisible()
            return
        this.UpdateSelection()
        this.ShowPreviews(true)
        this.UpdateFocusVisuals()
    }

    EnsureSelectedIconVisible() {
        if this.SelectedAppIndex >= this.VisibleStart
            && this.SelectedAppIndex < this.VisibleStart + this.VisibleCount
            return true

        ; 应用过多时重建当前的 11 个图标窗口。
        selectedIndex := this.SelectedAppIndex
        apps := this.Apps
        originHwnd := this.OriginHwnd
        state := {
            Pinned: this.Pinned,
            FocusLayer: this.FocusLayer,
            ReleaseArmed: this.ReleaseArmed
        }
        this.Close(false)
        ShowGlobalAppSwitcherAtIndex(apps, originHwnd, selectedIndex, state)
        return false
    }

    UpdateSelection() {
        visibleIndex := this.SelectedAppIndex - this.VisibleStart + 1
        if visibleIndex < 1 || visibleIndex > this.VisibleCount
            return
        try WinGetClientPos(
            &clientX,
            &clientY,
            &clientWidth,
            &clientHeight,
            "ahk_id " this.Window.Hwnd
        )
        catch
            return
        logicalX := this.Padding + this.IconAreaOffset
            + (visibleIndex - 1) * this.ItemWidth + 4
        logicalY := this.Padding + 1
        x := clientX + Round(logicalX * this.DpiScale)
        y := clientY + Round(logicalY * this.DpiScale)
        this.MoveOutlineAnimated(
            this.SelectionAnimation,
            this.SelectionOutline,
            x,
            y,
            68,
            68
        )
    }

    ShowPreviews(rebuild := false) {
        if this.Closed
            return
        if rebuild
            this.ClosePreviews()
        if IsObject(this.PreviewGui)
            return

        app := this.Apps[this.SelectedAppIndex]
        if app.Windows.Length = 0
            return
        this.PreviewOpen := true
        this.SelectedWindowIndex := Min(this.SelectedWindowIndex, app.Windows.Length)
        this.BuildPreviewGui(app)
    }

    BuildPreviewGui(app) {
        count := app.Windows.Length
        gap := 12
        cardWidth := count = 1 ? 420 : 340
        cardHeight := 220
        maxWidth := Floor(
            (this.WorkArea.Right - this.WorkArea.Left) / this.DpiScale
        ) - 60
        columns := Min(count, Max(1, Floor((maxWidth + gap) / (cardWidth + gap))))
        rows := Ceil(count / columns)
        this.PreviewColumns := columns
        this.PreviewRows := rows
        previewWidth := columns * cardWidth + (columns - 1) * gap + 24
        previewHeight := rows * cardHeight + (rows - 1) * gap + 24

        this.PreviewGui := Gui(
            "+AlwaysOnTop -Caption +ToolWindow +E0x08000000 +Owner"
                this.Window.Hwnd,
            app.Name " 窗口"
        )
        this.PreviewGui.BackColor := this.Theme.Window
        this.PreviewGui.MarginX := 0
        this.PreviewGui.MarginY := 0
        this.PreviewCards := []

        for index, window in app.Windows {
            column := Mod(index - 1, columns)
            row := Floor((index - 1) / columns)
            x := 12 + column * (cardWidth + gap)
            y := 12 + row * (cardHeight + gap)
            previewHeightInner := cardHeight - 42

            placeholder := this.PreviewGui.AddText(
                "x" (x + 3) " y" (y + 3)
                    " w" (cardWidth - 6) " h" (previewHeightInner - 6)
                    " Center 0x200 Background" this.Theme.Preview,
                window.State = "已最小化" ? "窗口已最小化" : "正在载入预览…"
            )
            placeholder.SetFont(
                "s9 c" this.Theme.PlaceholderText,
                "Segoe UI Variable Text"
            )
            footer := this.PreviewGui.AddText(
                "x" (x + 3) " y" (y + previewHeightInner)
                    " w" (cardWidth - 6) " h38 Background" this.Theme.Footer
            )
            title := this.PreviewGui.AddText(
                "x" (x + 13) " y" (y + previewHeightInner + 3)
                    " w" (cardWidth - 26) " h32 0x200 0x4000 Background"
                    this.Theme.Footer,
                window.Title
            )
            title.SetFont("s9 c" this.Theme.Title, "Segoe UI Variable Text")
            SetRoundedControl(placeholder.Hwnd, 10)
            SetRoundedControl(footer.Hwnd, 10)
            this.PreviewCards.Push({
                X: x,
                Y: y,
                Width: cardWidth,
                Height: cardHeight,
                PreviewX: x + 4,
                PreviewY: y + 4,
                PreviewWidth: cardWidth - 8,
                PreviewHeight: previewHeightInner - 8,
                Placeholder: placeholder
            })
        }

        physicalPreviewWidth := Round(previewWidth * this.DpiScale)
        physicalPreviewHeight := Round(previewHeight * this.DpiScale)
        previewX := this.WorkArea.Left + Floor(
            (this.WorkArea.Right - this.WorkArea.Left - physicalPreviewWidth) / 2
        )
        previewY := this.MainY
            + Round((this.MainHeight + 14) * this.DpiScale)
        if previewY + physicalPreviewHeight > this.WorkArea.Bottom - 12
            previewY := this.MainY
                - Round((previewHeight + 14) * this.DpiScale)
        this.PreviewX := previewX
        this.PreviewY := Max(this.WorkArea.Top + 12, previewY)
        this.PreviewGui.Show(
            "x" this.PreviewX " y" this.PreviewY
                " w" previewWidth " h" previewHeight " NoActivate"
        )
        ApplyWindowSwitcherBackdrop(this.PreviewGui.Hwnd, this.Theme.IsDark)
        SetRoundedControl(this.PreviewGui.Hwnd, 13)
        this.RegisterPreviewThumbnails(app)
        this.CreatePreviewOutline()
        this.UpdatePreviewSelection()
        this.UpdateFocusVisuals()
    }

    RegisterPreviewThumbnails(app) {
        for index, card in this.PreviewCards {
            window := app.Windows[index]
            if window.State = "已最小化"
                continue
            thumbnail := this.RegisterPreviewThumbnail(card, window.Hwnd)
            if thumbnail {
                this.Thumbnails.Push(thumbnail)
                card.Placeholder.Visible := false
            } else {
                card.Placeholder.Text := "窗口预览不可用"
            }
        }
    }

    RegisterPreviewThumbnail(card, sourceHwnd) {
        return RegisterDwmThumbnail(
            this.PreviewGui.Hwnd,
            sourceHwnd,
            card.PreviewX,
            card.PreviewY,
            card.PreviewWidth,
            card.PreviewHeight
        )
    }


    CreatePreviewOutline() {
        this.PreviewOutline := Gui(
            "+AlwaysOnTop -Caption +ToolWindow +E0x08000000 +Owner"
                this.Window.Hwnd
        )
        this.PreviewOutline.BackColor := this.Theme.Accent
        card := this.PreviewCards[1]
        this.PreviewOutline.Show("Hide w" card.Width " h" card.Height)
        SetRoundedWindowBorder(this.PreviewOutline.Hwnd, 3, 11)
    }

    MovePreview(direction) {
        if !this.PreviewOpen {
            this.ShowPreviews()
            return
        }
        count := this.Apps[this.SelectedAppIndex].Windows.Length
        this.SelectedWindowIndex += direction
        while this.SelectedWindowIndex < 1
            this.SelectedWindowIndex += count
        while this.SelectedWindowIndex > count
            this.SelectedWindowIndex -= count
        this.FocusLayer := "previews"
        this.UpdatePreviewSelection()
        this.UpdateFocusVisuals()
    }

    MoveHorizontal(direction) {
        this.Move(direction)
    }

    MoveVertical(direction) {
        this.MovePreview(direction)
    }

    MoveToBoundary(toEnd := false) {
        this.SelectedWindowIndex := toEnd ? this.PreviewCards.Length : 1
        this.UpdatePreviewSelection()
    }

    SelectNumber(number) {
        if number < 1 || number > 9
            return
        if number <= this.PreviewCards.Length {
            this.SelectedWindowIndex := number
            this.UpdatePreviewSelection()
        }
    }

    TogglePinned() {
        if this.Pinned {
            ; 固定模式下再次按 Space 表示放弃本次切换，而不是回到一个
            ; 缺少明确退出时机的瞬时状态。
            this.Cancel()
            return
        }
        this.Pinned := true
        this.ReleaseArmed := false
    }

    UpdateFocusVisuals() {
        if this.Closed
            return
        ; 应用框说明当前分组，预览框说明松开 Alt 后真正激活的窗口。
        this.UpdateSelection()
        this.UpdatePreviewSelection()
    }

    UpdatePreviewSelection() {
        if !IsObject(this.PreviewOutline) || this.PreviewCards.Length = 0
            return
        card := this.PreviewCards[this.SelectedWindowIndex]
        try WinGetClientPos(
            &clientX,
            &clientY,
            &clientWidth,
            &clientHeight,
            "ahk_id " this.PreviewGui.Hwnd
        )
        catch
            return
        this.MoveOutlineAnimated(
            this.PreviewAnimation,
            this.PreviewOutline,
            clientX + Round(card.X * this.DpiScale),
            clientY + Round(card.Y * this.DpiScale),
            card.Width,
            card.Height
        )
    }

    MoveOutlineAnimated(animation, outline, targetX, targetY, width, height) {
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
            SetTimer animation.Timer, 0
            outline.Show(
                "x" Round(targetX) " y" Round(targetY)
                    " w" width " h" height " NoActivate"
            )
            return
        }

        if animation.TargetX = targetX && animation.TargetY = targetY {
            try outline.Show("NoActivate")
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
        animation.CurrentX := animation.FromX
            + (animation.TargetX - animation.FromX) * eased
        animation.CurrentY := animation.FromY
            + (animation.TargetY - animation.FromY) * eased
        try DllCall(
            "user32\SetWindowPos",
            "Ptr", animation.Outline.Hwnd,
            "Ptr", 0,
            "Int", Round(animation.CurrentX),
            "Int", Round(animation.CurrentY),
            "Int", 0,
            "Int", 0,
            "UInt", 0x15 ; SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE
        )
        if progress >= 1 {
            animation.Active := false
            SetTimer animation.Timer, 0
        }
    }

    ResetOutlineAnimation(animation) {
        animation.Active := false
        animation.Initialized := false
        SetTimer animation.Timer, 0
    }

    WatchAltRelease() {
        if this.Closed {
            SetTimer this.ReleaseWatcher, 0
            return
        }
        if this.Pinned
            return
        altDown := GetKeyState("LAlt", "P") || GetKeyState("RAlt", "P")
        if altDown {
            this.ReleaseArmed := true
            return
        }
        if this.ReleaseArmed
            this.Commit()
    }

    WatchFocus() {
        if this.Closed {
            SetTimer this.FocusWatcher, 0
            return
        }
        if A_TickCount < this.FocusCheckReadyAt
            return
        if this.Pinned
            return
        active := WinExist("A")
        if !this.IsOwnedWindow(active)
            this.Cancel()
    }

    IsOwnedWindow(hwnd) {
        if !hwnd
            return false
        if hwnd = this.Window.Hwnd
            return true
        if IsObject(this.PreviewGui) && hwnd = this.PreviewGui.Hwnd
            return true
        if IsObject(this.SelectionOutline) && hwnd = this.SelectionOutline.Hwnd
            return true
        if IsObject(this.PreviewOutline) && hwnd = this.PreviewOutline.Hwnd
            return true
        return false
    }

    Commit(*) {
        if this.Closed
            return
        app := this.Apps[this.SelectedAppIndex]
        index := this.PreviewOpen ? this.SelectedWindowIndex : 1
        index := Min(index, app.Windows.Length)
        window := app.Windows[index]
        this.Close()
        ActivateGlobalSwitcherWindow(window)
    }

    Cancel(*) {
        if this.Closed
            return
        origin := this.OriginHwnd
        this.Close()
        if origin && WinExist("ahk_id " origin)
            try WinActivate "ahk_id " origin
    }

    ClosePreviews() {
        this.ResetOutlineAnimation(this.PreviewAnimation)
        UnregisterDwmThumbnails(this.Thumbnails)
        this.Thumbnails := []
        if IsObject(this.PreviewOutline)
            try this.PreviewOutline.Destroy()
        this.PreviewOutline := 0
        if IsObject(this.PreviewGui)
            try this.PreviewGui.Destroy()
        this.PreviewGui := 0
        this.PreviewCards := []
    }

    Close(clearGlobal := true) {
        global activeGlobalAppSwitcher
        if this.Closed
            return
        this.Closed := true
        this.ResetOutlineAnimation(this.SelectionAnimation)
        this.ResetOutlineAnimation(this.PreviewAnimation)
        SetTimer this.FocusWatcher, 0
        SetTimer this.ReleaseWatcher, 0
        this.ClosePreviews()
        if IsObject(this.SelectionOutline)
            try this.SelectionOutline.Destroy()
        this.SelectionOutline := 0
        try this.Window.Destroy()
        if clearGlobal && IsObject(activeGlobalAppSwitcher)
            && activeGlobalAppSwitcher = this
            activeGlobalAppSwitcher := 0
    }
}

