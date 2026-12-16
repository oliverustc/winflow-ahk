#Requires AutoHotkey v2.0
#Include %A_ScriptDir%\config\user_config.ahk
#Include %A_ScriptDir%\lib\window_activation.ahk
#Include %A_ScriptDir%\lib\window_desktop.ahk
#Include %A_ScriptDir%\lib\switcher_appearance.ahk
#Include %A_ScriptDir%\lib\dwm_thumbnail.ahk
#Include %A_ScriptDir%\lib\global_switcher_resources.ahk
#Include %A_ScriptDir%\lib\switcher_search.ahk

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
IsGlobalAppSwitcherFocused() {
    global activeGlobalAppSwitcher
    return IsGlobalAppSwitcherOpen()
        && activeGlobalAppSwitcher.IsOwnedWindow(WinExist("A"))
}
IsGlobalAppSwitcherSearchOpen() {
    global activeGlobalAppSwitcher
    return IsGlobalAppSwitcherOpen() && activeGlobalAppSwitcher.SearchMode
}

ParseGlobalSwitcherReleaseKeys(triggerHotkey) {
    hotkeyStr := Trim(triggerHotkey)
    if hotkeyStr = ""
        return ["LAlt", "RAlt"]

    if InStr(hotkeyStr, "&") {
        parts := StrSplit(hotkeyStr, "&", " `t")
        if parts.Length >= 2 {
            prefixKey := RegExReplace(parts[1], "^[~*$<>!^+ #]+")
            if prefixKey != ""
                return [prefixKey]
        }
    }

    primaryKeys := []
    shiftKeys := []
    seen := Map()
    idx := 1
    len := StrLen(hotkeyStr)
    while idx <= len {
        ch := SubStr(hotkeyStr, idx, 1)
        if ch = "~" || ch = "*" || ch = "$" {
            idx += 1
            continue
        }
        side := ""
        if (ch = "<" || ch = ">") && idx < len {
            nextCh := SubStr(hotkeyStr, idx + 1, 1)
            if nextCh = "!" || nextCh = "^" || nextCh = "#" || nextCh = "+" {
                side := ch
                ch := nextCh
                idx += 1
            }
        }
        if ch = "!" {
            for keyName in (side = "<" ? ["LAlt"] : side = ">" ? ["RAlt"] : ["LAlt", "RAlt"]) {
                if !seen.Has(keyName) {
                    seen[keyName] := true
                    primaryKeys.Push(keyName)
                }
            }
            idx += 1
            continue
        }
        if ch = "^" {
            for keyName in (side = "<" ? ["LCtrl"] : side = ">" ? ["RCtrl"] : ["LCtrl", "RCtrl"]) {
                if !seen.Has(keyName) {
                    seen[keyName] := true
                    primaryKeys.Push(keyName)
                }
            }
            idx += 1
            continue
        }
        if ch = "#" {
            for keyName in (side = "<" ? ["LWin"] : side = ">" ? ["RWin"] : ["LWin", "RWin"]) {
                if !seen.Has(keyName) {
                    seen[keyName] := true
                    primaryKeys.Push(keyName)
                }
            }
            idx += 1
            continue
        }
        if ch = "+" {
            for keyName in (side = "<" ? ["LShift"] : side = ">" ? ["RShift"] : ["LShift", "RShift"]) {
                if !seen.Has(keyName) {
                    seen[keyName] := true
                    shiftKeys.Push(keyName)
                }
            }
            idx += 1
            continue
        }
        break
    }

    if primaryKeys.Length > 0
        return primaryKeys
    return shiftKeys
}

ActivateGlobalSwitcherWindow(window) {
    return ActivateWindowRecord(window)
}

class GlobalAppSwitcher {
    __New(apps, originHwnd, direction := 1, triggerHotkey := "") {
        this.AllApps := apps
        this.Apps := apps
        this.OriginHwnd := originHwnd
        this.SelectedAppIndex := this.GetInitialIndex(direction)
        this.SelectedWindowIndex := this.GetInitialWindowIndex(direction)
        this.Closed := false
        this.PreviewOpen := false
        this.FocusLayer := "previews"
        this.ReleaseKeys := ParseGlobalSwitcherReleaseKeys(triggerHotkey)
        this.Pinned := this.ReleaseKeys.Length = 0
        this.ReleaseArmed := this.ReleaseKeys.Length > 0
        this.SearchMode := false
        this.SearchQuery := ""
        this.SearchGui := 0
        this.SearchEdit := 0
        this.SearchCountText := 0
        this.SearchIconHandle := 0
        this.EmptySearchLabel := 0
        this.SearchDebounceTimer := ObjBindMethod(this, "ApplySearchFilter")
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
        this.ItemHeight := 94
        this.Padding := 10
        this.TopIndexY := 8
        this.TopIndexHeight := 16
        this.IconOutlineSize := 64
        this.IconOutlineY := 26
        this.IconTopY := this.IconOutlineY + Floor((this.IconOutlineSize - this.IconSize) / 2)
        this.BottomBadgeY := this.IconOutlineY + this.IconOutlineSize + 2
        this.BottomBadgeHeight := 15
        this.HighlightedIndexSlot := 0
        this.IconControls := []
        this.BadgeControls := []
        this.IndexControls := []
        this.Thumbnails := []
        this.PreviewCards := []
        this.PreviewSlots := []
        this.SelectionOutline := 0
        this.PreviewOutline := 0
        this.PreviewGui := 0
        this.LeftOverflowControl := 0
        this.RightOverflowControl := 0
        this.OverflowIcons := []
        this.FocusWatcher := ObjBindMethod(this, "WatchFocus")
        this.ReleaseWatcher := ObjBindMethod(this, "WatchReleaseKeys")
        this.FocusCheckReadyAt := 0
        this.Theme := GetWindowSwitcherTheme()
        ; 多显示器缩放比例不一致时固定使用主显示器，避免 GUI DPI 上下文、
        ; 工作区物理坐标和独立选中框之间发生二次换算或累计偏移。
        primaryDisplay := GlobalSwitcherGetPrimaryDisplay()
        this.WorkArea := primaryDisplay.WorkArea
        this.DpiScale := primaryDisplay.DpiScale
        this.PendingCloses := Map()
        this.CloseWatcher := ObjBindMethod(this, "WatchPendingCloses")
        this.BuildMainGui()
    }

    GetInitialIndex(direction) {
        if this.Apps.Length <= 1
            return 1
        return direction > 0 ? 2 : this.Apps.Length
    }

    GetInitialWindowIndex(direction) {
        if this.Apps.Length = 1 && this.Apps[1].Windows.Length > 1
            return direction > 0 ? 2 : this.Apps[1].Windows.Length
        return 1
    }

    BuildMainGui() {
        global GLOBAL_SWITCHER_VISIBLE_APP_COUNT
        configuredCount := Max(1, Round(GLOBAL_SWITCHER_VISIBLE_APP_COUNT))
        visibleCount := Min(this.Apps.Length, configuredCount)
        if !this.HasOwnProp("VisibleStart")
            this.VisibleStart := 1
        if visibleCount > 0 {
            if this.SelectedAppIndex < this.VisibleStart
                this.VisibleStart := this.SelectedAppIndex
            else if this.SelectedAppIndex > this.VisibleStart + visibleCount - 1
                this.VisibleStart := this.SelectedAppIndex - visibleCount + 1
            this.VisibleStart := Max(
                1,
                Min(this.VisibleStart, this.Apps.Length - visibleCount + 1)
            )
        } else {
            this.VisibleStart := 1
        }
        this.VisibleCount := visibleCount
        this.HasPreviousApps := visibleCount > 0 && this.VisibleStart > 1
        this.HasNextApps := visibleCount > 0 && this.VisibleStart + visibleCount - 1 < this.Apps.Length
        this.OverflowWidth := Round(this.ItemWidth / 2)
        this.IconAreaOffset := this.HasPreviousApps ? this.OverflowWidth : 0
        this.MainWidth := visibleCount > 0
            ? this.Padding * 2 + visibleCount * this.ItemWidth
                + (this.HasPreviousApps ? this.OverflowWidth : 0)
                + (this.HasNextApps ? this.OverflowWidth : 0)
            : 320
        this.MainHeight := this.Padding * 2 + this.ItemHeight

        if this.HasOwnProp("Window") {
            this.BuildVisibleIcons()
            this.BuildOverflowIndicators()
            this.UpdateEmptySearchLabel()
            return
        }

        this.Window := Gui(
            "+AlwaysOnTop -Caption +ToolWindow",
            "全局应用切换器"
        )
        this.Window.BackColor := GetWindowSwitcherBackColor(this.Theme)
        this.Window.MarginX := 0
        this.Window.MarginY := 0
        this.Window.OnEvent("Escape", ObjBindMethod(this, "Cancel"))
        this.BuildVisibleIcons()
        this.BuildOverflowIndicators()
        this.UpdateEmptySearchLabel()
    }

    UpdateEmptySearchLabel() {
        if !IsObject(this.EmptySearchLabel) {
            this.EmptySearchLabel := this.Window.AddText(
                "x0 y0 w320 h70 Hidden Center 0x200 BackgroundTrans",
                "没有匹配的应用或窗口"
            )
            this.EmptySearchLabel.SetFont("s10 c" this.Theme.PlaceholderText, "Segoe UI Variable Text")
        }
        if this.VisibleCount = 0 {
            this.EmptySearchLabel.Move(0, this.Padding, this.MainWidth, this.ItemHeight)
            this.EmptySearchLabel.Visible := true
        } else {
            this.EmptySearchLabel.Visible := false
        }
    }

    BuildVisibleIcons() {
        Loop this.VisibleCount {
            index := A_Index
            app := this.Apps[this.VisibleStart + index - 1]
            x := this.Padding + this.IconAreaOffset + (index - 1) * this.ItemWidth
            y := this.IconTopY
            if index > this.IconControls.Length {
                ; 图片和文字备用图标分别保留，避免控件类型改变时重建 GUI。
                picture := this.Window.AddPicture("x0 y0 w50 h50 Hidden")
                fallback := this.Window.AddText("x0 y0 w50 h50 Hidden Center 0x200 Background" this.Theme.Footer)
                fallback.SetFont("s20 Bold c" this.Theme.Header, "Segoe UI Variable Text")
                SetRoundedControl(fallback.Hwnd, 10)
                this.IconControls.Push({Picture: picture, Fallback: fallback, Key: ""})
                mutedColor := this.Theme.IsDark ? "8E95A0" : "787F8A"
                badge := this.Window.AddText(
                    "x0 y0 w" this.ItemWidth " h" this.BottomBadgeHeight " Hidden Center 0x200 BackgroundTrans"
                )
                badge.SetFont("s8 Norm c" mutedColor, "Segoe UI Variable Text")
                this.BadgeControls.Push(badge)
                indexBadge := this.Window.AddText(
                    "x0 y0 w" this.ItemWidth " h" this.TopIndexHeight " Hidden Center 0x200 BackgroundTrans"
                )
                indexBadge.SetFont("s8.5 Norm c" mutedColor, "Segoe UI Variable Text")
                this.IndexControls.Push(indexBadge)
                for control in [picture, fallback, badge, indexBadge] {
                    control.OnEvent("Click", ObjBindMethod(this, "OnIconClick", index))
                    control.OnEvent("DoubleClick", ObjBindMethod(this, "OnIconDoubleClick", index))
                }
            }
            slot := this.IconControls[index]
            slot.Picture.Move(x + 13, y, this.IconSize, this.IconSize)
            slot.Fallback.Move(x + 13, y, this.IconSize, this.IconSize)
            if slot.Key != app.Key {
                sampleHwnd := app.Windows.Length ? app.Windows[1].Hwnd : 0
                handle := GlobalSwitcherGetIcon(
                    app.ProcessPath,
                    Max(32, Round(this.IconSize * this.DpiScale)),
                    sampleHwnd,
                    app.Key
                )
                slot.HasIcon := false
                if handle {
                    try {
                        slot.Picture.Value := "HICON:*" handle
                        slot.HasIcon := true
                    }
                }
                slot.Fallback.Text := StrUpper(SubStr(app.Name, 1, 1))
                slot.Key := app.Key
            }
            slot.Picture.Visible := slot.HasIcon
            slot.Fallback.Visible := !slot.HasIcon
            badge := this.BadgeControls[index]
            badge.Move(x, this.BottomBadgeY, this.ItemWidth, this.BottomBadgeHeight)
            badge.Text := "×" app.Windows.Length
            badge.Visible := app.Windows.Length > 1
            indexBadge := this.IndexControls[index]
            indexBadge.Move(x, this.TopIndexY, this.ItemWidth, this.TopIndexHeight)
            indexBadge.Text := index
            indexBadge.Visible := index <= 9
        }
        for index, slot in this.IconControls {
            if index <= this.VisibleCount
                continue
            slot.Picture.Visible := false
            slot.Fallback.Visible := false
            this.BadgeControls[index].Visible := false
            this.IndexControls[index].Visible := false
        }
    }

    BuildOverflowIndicators() {
        pillWidth := 26
        pillHeight := 44
        pillY := this.IconOutlineY + Floor((this.IconOutlineSize - pillHeight) / 2)
        leftX := this.Padding + Floor((this.OverflowWidth - pillWidth) / 2)
        rightX := this.Padding + this.IconAreaOffset + this.VisibleCount * this.ItemWidth
            + Floor((this.OverflowWidth - pillWidth) / 2)

        if !IsObject(this.LeftOverflowControl) {
            this.LeftOverflowControl := this.AddOverflowIndicator(leftX, pillY, pillWidth, pillHeight, -1)
            this.LeftOverflowControl.OnEvent("Click", (*) => this.MovePage(-1))
        }
        if !IsObject(this.RightOverflowControl) {
            this.RightOverflowControl := this.AddOverflowIndicator(rightX, pillY, pillWidth, pillHeight, 1)
            this.RightOverflowControl.OnEvent("Click", (*) => this.MovePage(1))
        }
        this.LeftOverflowControl.Move(leftX, pillY)
        this.LeftOverflowControl.Visible := this.HasPreviousApps
        this.RightOverflowControl.Move(rightX, pillY)
        this.RightOverflowControl.Visible := this.HasNextApps
    }

    OnIconClick(slotIndex, *) {
        appIndex := this.VisibleStart + slotIndex - 1
        this.SelectAppIndex(appIndex)
    }

    OnIconDoubleClick(slotIndex, *) {
        appIndex := this.VisibleStart + slotIndex - 1
        this.SelectAppIndex(appIndex)
        this.Commit()
    }

    OnPreviewCardClick(slotIndex, *) {
        if this.Closed || slotIndex < 1 || slotIndex > this.PreviewCards.Length
            return
        this.SelectedWindowIndex := slotIndex
        this.UpdatePreviewSelection()
        this.Commit()
    }

    RefreshMainGui() {
        previousCritical := A_IsCritical
        Critical
        try {
            this.BuildMainGui()
            physicalWidth := Round(this.MainWidth * this.DpiScale)
            this.MainX := this.WorkArea.Left + Floor((this.WorkArea.Right - this.WorkArea.Left - physicalWidth) / 2)
            this.Window.Show("x" this.MainX " y" this.MainY " w" this.MainWidth " h" this.MainHeight " NoActivate")
            this.UpdateSelection()
        } finally {
            Critical previousCritical
        }
    }

    AddOverflowIndicator(x, y, width, height, direction) {
        hIcon := CreateFluentChevronIcon(direction, width, height, this.Theme.IsDark, this.DpiScale)
        if hIcon {
            this.OverflowIcons.Push(hIcon)
            control := this.Window.AddPicture(
                "x" x " y" y " w" width " h" height " Hidden BackgroundTrans",
                "HICON:*" hIcon
            )
            return control
        }
        control := this.Window.AddText(
            "x" x " y" y " w" width " h" height " Hidden Center 0x200 BackgroundTrans",
            direction < 0 ? "‹" : "›"
        )
        control.SetFont("s18 Norm c" this.Theme.Header, "Segoe UI Variable Text")
        return control
    }

    Show() {
        global GLOBAL_SWITCHER_ANIMATION_DURATION_MS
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
        StartWindowFadeIn(this.Window.Hwnd, Min(75, GLOBAL_SWITCHER_ANIMATION_DURATION_MS), this.Theme.IsDark)
        this.CreateSelectionOutline()
        this.UpdateSelection()
        ; 选中应用时立即展示它的全部窗口，无需再按一次辅助快捷键。
        this.ShowPreviews()
        this.UpdateFocusVisuals()

        this.FocusCheckReadyAt := A_TickCount + 350
        SetTimer this.FocusWatcher, 100
        if this.ReleaseKeys.Length > 0
            SetTimer this.ReleaseWatcher, 25
    }

    CreateSelectionOutline() {
        this.SelectionOutline := CreateFluentOutlineWindow(this.Window.Hwnd)
        this.RenderOutline(this.SelectionOutline, this.IconOutlineSize, this.IconOutlineSize)
    }

    Move(direction) {
        this.FlushPendingSearchFilter()
        if this.Closed || this.Apps.Length = 0
            return
        if this.Apps.Length = 1 {
            this.MovePreview(direction)
            return
        }

        next := this.SelectedAppIndex + direction
        while next < 1
            next += this.Apps.Length
        while next > this.Apps.Length
            next -= this.Apps.Length
        this.SelectedAppIndex := next
        this.SelectedWindowIndex := 1
        this.FocusLayer := "previews"

        this.EnsureSelectedIconVisible()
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
        this.EnsureSelectedIconVisible()
        this.UpdateSelection()
        this.ShowPreviews(true)
        this.UpdateFocusVisuals()
    }

    EnsureSelectedIconVisible() {
        if this.SelectedAppIndex >= this.VisibleStart
            && this.SelectedAppIndex < this.VisibleStart + this.VisibleCount
            return

        this.VisibleStart := Max(1, Min(
            this.SelectedAppIndex - Floor(this.VisibleCount / 2),
            this.Apps.Length - this.VisibleCount + 1
        ))
        this.RefreshMainGui()
    }

    UpdateSelection() {
        if this.Apps.Length = 0 || this.VisibleCount = 0 {
            this.UpdateIndexHighlight(0)
            if IsObject(this.SelectionOutline) {
                this.ResetOutlineAnimation(this.SelectionAnimation)
                try DllCall("user32\ShowWindow", "Ptr", this.SelectionOutline.Hwnd, "Int", 0)
            }
            return
        }
        visibleIndex := this.SelectedAppIndex - this.VisibleStart + 1
        if visibleIndex < 1 || visibleIndex > this.VisibleCount {
            this.UpdateIndexHighlight(0)
            return
        }
        this.UpdateIndexHighlight(visibleIndex)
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
            + (visibleIndex - 1) * this.ItemWidth
            + Floor((this.ItemWidth - this.IconOutlineSize) / 2)
        logicalY := this.IconOutlineY
        x := clientX + Round(logicalX * this.DpiScale)
        y := clientY + Round(logicalY * this.DpiScale)
        this.MoveOutlineAnimated(
            this.SelectionAnimation,
            this.SelectionOutline,
            x,
            y,
            this.IconOutlineSize,
            this.IconOutlineSize
        )
    }

    UpdateIndexHighlight(selectedSlot) {
        mutedColor := this.Theme.IsDark ? "8E95A0" : "787F8A"
        prevSlot := this.HighlightedIndexSlot
        if prevSlot >= 1 && prevSlot <= this.IndexControls.Length && prevSlot != selectedSlot {
            this.IndexControls[prevSlot].SetFont("s8.5 Norm c" mutedColor, "Segoe UI Variable Text")
            this.IndexControls[prevSlot].Redraw()
        }
        if selectedSlot >= 1 && selectedSlot <= this.IndexControls.Length && selectedSlot <= 9 {
            this.IndexControls[selectedSlot].SetFont("s8.5 Bold c" this.Theme.Accent, "Segoe UI Variable Text")
            this.IndexControls[selectedSlot].Redraw()
        }
        this.HighlightedIndexSlot := selectedSlot
    }

    ShowPreviews(rebuild := false) {
        if this.Closed
            return
        if this.Apps.Length = 0 {
            this.HidePreviews()
            return
        }
        if IsObject(this.PreviewGui) && !rebuild
            return

        this.SelectedAppIndex := Min(Max(1, this.SelectedAppIndex), this.Apps.Length)
        app := this.Apps[this.SelectedAppIndex]
        if app.Windows.Length = 0 {
            this.HidePreviews()
            return
        }
        this.PreviewOpen := true
        this.SelectedWindowIndex := Min(Max(1, this.SelectedWindowIndex), app.Windows.Length)
        this.BuildPreviewGui(app)
    }

    HidePreviews() {
        this.PreviewOpen := false
        this.ResetOutlineAnimation(this.PreviewAnimation)
        if IsObject(this.PreviewOutline)
            try DllCall("user32\ShowWindow", "Ptr", this.PreviewOutline.Hwnd, "Int", 0)
        if IsObject(this.PreviewGui)
            try this.PreviewGui.Hide()
    }

    BuildPreviewGui(app) {
        previousCritical := A_IsCritical
        Critical
        try {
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

            createdPreviewGui := false
            if !IsObject(this.PreviewGui) {
                createdPreviewGui := true
                this.PreviewGui := Gui(
                    "+AlwaysOnTop -Caption +ToolWindow +E0x08000000 +Owner" this.Window.Hwnd,
                    app.Name " 窗口"
                )
                this.PreviewGui.BackColor := GetWindowSwitcherBackColor(this.Theme)
                this.PreviewGui.MarginX := 0
                this.PreviewGui.MarginY := 0
                ApplyWindowSwitcherBackdrop(this.PreviewGui.Hwnd, this.Theme.IsDark)
            }
            this.PreviewGui.Title := app.Name " 窗口"
            ; 缩略图按源 HWND 管理，避免最小化窗口导致数组索引错位。
            oldThumbnails := Map()
            for slot in this.PreviewSlots {
                if slot.Thumbnail
                    oldThumbnails[slot.SourceHwnd] := slot.Thumbnail
                slot.Thumbnail := 0
            }
            this.PreviewCards := []
            for index, window in app.Windows {
                if index > this.PreviewSlots.Length {
                    placeholder := this.PreviewGui.AddText("x0 y0 w1 h1 Center 0x200 Background" this.Theme.Preview)
                    placeholder.SetFont("s9 c" this.Theme.PlaceholderText, "Segoe UI Variable Text")
                    hit := this.PreviewGui.AddText("x0 y0 w1 h1 BackgroundTrans", "")
                    footer := this.PreviewGui.AddText("x0 y0 w1 h1 Background" this.Theme.Footer)
                    title := this.PreviewGui.AddText("x0 y0 w1 h1 0x200 0x4000 Background" this.Theme.Footer)
                    title.SetFont("s9 c" this.Theme.Title, "Segoe UI Variable Text")
                    for control in [placeholder, hit, footer, title]
                        control.OnEvent("Click", ObjBindMethod(this, "OnPreviewCardClick", index))
                    this.PreviewSlots.Push({Placeholder: placeholder, Hit: hit, Footer: footer, Title: title, Thumbnail: 0, SourceHwnd: 0})
                }
                card := this.PreviewSlots[index]
                x := 12 + Mod(index - 1, columns) * (cardWidth + gap)
                y := 12 + Floor((index - 1) / columns) * (cardHeight + gap)
                innerHeight := cardHeight - 42
                card.X := x
                card.Y := y
                card.Width := cardWidth
                card.Height := cardHeight
                card.PreviewX := x + 4
                card.PreviewY := y + 4
                card.PreviewWidth := cardWidth - 8
                card.PreviewHeight := innerHeight - 8
                card.SourceHwnd := window.Hwnd
                card.Placeholder.Move(x + 3, y + 3, cardWidth - 6, innerHeight - 6)
                card.Hit.Move(x + 3, y + 3, cardWidth - 6, innerHeight - 6)
                card.Footer.Move(x + 3, y + innerHeight, cardWidth - 6, 38)
                card.Title.Move(x + 13, y + innerHeight + 3, cardWidth - 26, 32)
                card.Title.Text := window.Title
                card.Placeholder.Text := window.State = "已最小化" ? "窗口已最小化" : "正在载入预览…"
                card.Hit.Visible := true
                card.Footer.Visible := true
                card.Title.Visible := true
                if oldThumbnails.Has(window.Hwnd) {
                    thumbnail := oldThumbnails[window.Hwnd]
                    oldThumbnails.Delete(window.Hwnd)
                    if window.State != "已最小化" && UpdateDwmThumbnail(thumbnail, this.PreviewGui.Hwnd, card.PreviewX, card.PreviewY, card.PreviewWidth, card.PreviewHeight)
                        card.Thumbnail := thumbnail
                    else
                        UnregisterDwmThumbnail(thumbnail)
                }
                SetRoundedControl(card.Placeholder.Hwnd, 10)
                SetRoundedControl(card.Footer.Hwnd, 10)
                this.PreviewCards.Push(card)
            }
            for , thumbnail in oldThumbnails
                UnregisterDwmThumbnail(thumbnail)
            for index, slot in this.PreviewSlots {
                if index <= count
                    continue
                slot.Placeholder.Visible := false
                slot.Hit.Visible := false
                slot.Footer.Visible := false
                slot.Title.Visible := false
                slot.SourceHwnd := 0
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
            if createdPreviewGui {
                global GLOBAL_SWITCHER_ANIMATION_DURATION_MS
                StartWindowFadeIn(this.PreviewGui.Hwnd, Min(75, GLOBAL_SWITCHER_ANIMATION_DURATION_MS), this.Theme.IsDark)
            }
            this.RegisterPreviewThumbnails(app)
            if !IsObject(this.PreviewOutline)
                this.CreatePreviewOutline()
            else
                this.ResetOutlineAnimation(this.PreviewAnimation)
            this.UpdatePreviewSelection()
        } finally {
            Critical previousCritical
        }
    }

    RegisterPreviewThumbnails(app) {
        this.Thumbnails := []
        for index, card in this.PreviewCards {
            window := app.Windows[index]
            if !card.Thumbnail && window.State != "已最小化"
                card.Thumbnail := this.RegisterPreviewThumbnail(card, window.Hwnd)
            if card.Thumbnail
                this.Thumbnails.Push(card.Thumbnail)
            if !card.Thumbnail && window.State != "已最小化"
                card.Placeholder.Text := "窗口预览不可用"
            card.Placeholder.Visible := !card.Thumbnail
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
        this.PreviewOutline := CreateFluentOutlineWindow(this.Window.Hwnd)
        card := this.PreviewCards[1]
        this.RenderOutline(this.PreviewOutline, card.Width, card.Height)
    }

    RenderOutline(outline, width, height) {
        isPreview := outline = this.PreviewOutline
        RenderFluentOutline(
            outline.Hwnd,
            width,
            height,
            this.Theme.Accent,
            isPreview ? 2.2 : 2.0,
            isPreview ? 11 : 12,
            isPreview ? 0x08 : 0x22,
            0xF0,
            this.DpiScale
        )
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
        if this.Closed || this.PreviewCards.Length = 0
            return
        this.SelectedWindowIndex := toEnd ? this.PreviewCards.Length : 1
        this.UpdatePreviewSelection()
    }

    MovePage(direction) {
        this.FlushPendingSearchFilter()
        if this.Closed || this.Apps.Length = 0 || this.VisibleCount <= 0
            return
        maxStart := Max(1, this.Apps.Length - this.VisibleCount + 1)
        if maxStart <= 1
            return

        pageStep := Min(9, this.VisibleCount)
        newStart := direction > 0
            ? Min(maxStart, this.VisibleStart + pageStep)
            : Max(1, this.VisibleStart - pageStep)
        if newStart = this.VisibleStart
            return

        slotOffset := this.SelectedAppIndex - this.VisibleStart
        this.VisibleStart := newStart
        targetIndex := this.VisibleStart + slotOffset
        this.SelectedAppIndex := Min(
            Max(this.VisibleStart, targetIndex),
            Min(this.Apps.Length, this.VisibleStart + this.VisibleCount - 1)
        )
        this.SelectedWindowIndex := 1
        this.FocusLayer := "previews"
        this.RefreshMainGui()
        this.ShowPreviews(true)
        this.UpdateFocusVisuals()
    }

    SelectNumber(number) {
        this.FlushPendingSearchFilter()
        if this.Closed || number < 1 || number > 9
            return
        if number > this.VisibleCount
            return
        targetIndex := this.VisibleStart + number - 1
        if targetIndex <= this.Apps.Length
            this.SelectAppIndex(targetIndex)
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
        this.SelectedWindowIndex := Min(Max(1, this.SelectedWindowIndex), this.PreviewCards.Length)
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
            animation.Width := width
            animation.Height := height
            this.RenderOutline(outline, width, height)
            PositionFluentOutline(outline.Hwnd, targetX, targetY, true)
            return
        }

        if !animation.HasOwnProp("Width") || animation.Width != width || animation.Height != height {
            animation.Width := width
            animation.Height := height
            this.RenderOutline(outline, width, height)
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
        if !IsObject(animation)
            return
        animation.Active := false
        animation.Initialized := false
        if animation.HasProp("Timer") && animation.Timer
            SetTimer animation.Timer, 0
    }

    WatchReleaseKeys() {
        if this.Closed {
            if this.ReleaseWatcher
                SetTimer this.ReleaseWatcher, 0
            return
        }
        if this.Pinned || this.ReleaseKeys.Length = 0
            return
        for keyName in this.ReleaseKeys {
            if GetKeyState(keyName, "P") {
                this.ReleaseArmed := true
                return
            }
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
        if IsObject(this.Window) && hwnd = this.Window.Hwnd
            return true
        if IsObject(this.SearchGui) && hwnd = this.SearchGui.Hwnd
            return true
        if IsObject(this.PreviewGui) && hwnd = this.PreviewGui.Hwnd
            return true
        if IsObject(this.SelectionOutline) && hwnd = this.SelectionOutline.Hwnd
            return true
        if IsObject(this.PreviewOutline) && hwnd = this.PreviewOutline.Hwnd
            return true
        return false
    }

    EnterSearchMode() {
        if this.Closed
            return
        this.Pinned := true
        this.ReleaseArmed := false
        this.SearchMode := true
        this.BuildAndShowSearchGui()
        this.UpdateSearchCountLabel()
        try WinActivate "ahk_id " this.SearchGui.Hwnd
        try this.SearchEdit.Focus()
        this.SelectAllSearchText()
    }

    SelectAllSearchText() {
        if IsObject(this.SearchEdit)
            try SendMessage(0x00B1, 0, -1, this.SearchEdit.Hwnd) ; EM_SETSEL
    }

    BuildAndShowSearchGui() {
        searchWidth := 468
        searchHeight := 54
        if !IsObject(this.SearchGui) {
            this.SearchGui := Gui(
                "+AlwaysOnTop -Caption +ToolWindow +Owner" this.Window.Hwnd,
                "搜索应用与窗口"
            )
            this.SearchGui.BackColor := GetWindowSwitcherBackColor(this.Theme)
            this.SearchGui.MarginX := 0
            this.SearchGui.MarginY := 0
            ApplyWindowSwitcherBackdrop(this.SearchGui.Hwnd, this.Theme.IsDark)

            ; 一体式 Spotlight / Fluent 搜索胶囊底板，彻底消除生硬的独立矩形文本框感。
            pillBgColor := this.Theme.IsDark ? "14171D" : "FFFFFF"
            badgeBgColor := this.Theme.IsDark ? "232832" : "EEF2F7"
            pillBorderColor := this.Theme.IsDark ? "2A303B" : "D6DCE5"

            pillBorder := this.SearchGui.AddText(
                "x9 y7 w" (searchWidth - 18) " h40 Disabled Background" pillBorderColor
            )
            SetRoundedControl(pillBorder.Hwnd, 11)

            pillBg := this.SearchGui.AddText(
                "x10 y8 w" (searchWidth - 20) " h38 Disabled Background" pillBgColor
            )
            SetRoundedControl(pillBg.Hwnd, 10)

            ; 底部 2px WinUI 3 风格焦点强调光条。
            focusBar := this.SearchGui.AddText(
                "x20 y45 w" (searchWidth - 40) " h2 Disabled Background" this.Theme.Accent
            )
            SetRoundedControl(focusBar.Hwnd, 1)

            this.SearchIconHandle := CreateFluentSearchIcon(18, this.Theme.Accent, this.DpiScale)
            if this.SearchIconHandle {
                this.SearchGui.AddPicture(
                    "x22 y18 w18 h18 BackgroundTrans",
                    "HICON:*" this.SearchIconHandle
                )
            } else {
                fallbackIcon := this.SearchGui.AddText(
                    "x20 y15 w22 h24 Center 0x200 BackgroundTrans",
                    "/"
                )
                fallbackIcon.SetFont("s12 Bold c" this.Theme.Accent, "Segoe UI Variable Text")
            }

            this.SearchEdit := this.SearchGui.AddEdit(
                "x48 y16 w318 h24 -E0x200 Background" pillBgColor " c" this.Theme.Title,
                this.SearchQuery
            )
            this.SearchEdit.SetFont("s11.5 Norm", "Segoe UI Variable Text")
            placeholder := "搜索应用、窗口标题或拼音首字母…"
            try SendMessage(0x1501, 1, StrPtr(placeholder), this.SearchEdit.Hwnd) ; EM_SETCUEBANNER
            this.SearchEdit.OnEvent("Change", ObjBindMethod(this, "OnSearchEditChange"))

            this.SearchCountText := this.SearchGui.AddText(
                "x374 y16 w72 h22 Center 0x200 Background" badgeBgColor,
                ""
            )
            this.SearchCountText.SetFont("s8.5 Bold c" this.Theme.Secondary, "Segoe UI Variable Text")
            SetRoundedControl(this.SearchCountText.Hwnd, 11)
        }

        physW := Round(searchWidth * this.DpiScale)
        physH := Round(searchHeight * this.DpiScale)
        searchX := this.WorkArea.Left + Floor((this.WorkArea.Right - this.WorkArea.Left - physW) / 2)
        searchY := Max(
            this.WorkArea.Top + Round(10 * this.DpiScale),
            this.MainY - physH - Round(12 * this.DpiScale)
        )
        this.SearchGui.Show("x" searchX " y" searchY " w" searchWidth " h" searchHeight)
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
        filtered := FilterGlobalSwitcherApps(this.AllApps, query)
        this.Apps := filtered
        this.VisibleStart := 1
        this.SelectedAppIndex := 1
        this.SelectedWindowIndex := 1
        this.RefreshMainGui()
        if this.Apps.Length > 0 {
            this.ShowPreviews(true)
            this.UpdateFocusVisuals()
        } else {
            this.HidePreviews()
            this.UpdateSelection()
        }
        this.UpdateSearchCountLabel()
    }

    UpdateSearchCountLabel() {
        if !IsObject(this.SearchCountText)
            return
        if this.Apps.Length = 0 {
            this.SearchCountText.Text := "无匹配"
            return
        }
        this.SearchCountText.Text := this.Apps.Length " / " this.AllApps.Length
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

    SearchMoveVertical(direction) {
        this.FlushPendingSearchFilter()
        if this.Closed || this.Apps.Length = 0
            return
        app := this.Apps[this.SelectedAppIndex]
        if app.Windows.Length > 1 && this.PreviewOpen {
            this.MovePreview(direction)
            return
        }
        this.Move(direction)
    }

    HandleSearchEscape() {
        if this.Closed || !this.SearchMode
            return
        if IsObject(this.SearchEdit) && Trim(this.SearchEdit.Value) != "" {
            this.SearchEdit.Value := ""
            SetTimer this.SearchDebounceTimer, 0
            this.ApplySearchFilter()
            return
        }
        this.ExitSearchMode(false)
    }

    ExitSearchMode(clearQuery := true) {
        if this.Closed || !this.SearchMode
            return
        SetTimer this.SearchDebounceTimer, 0
        this.SearchMode := false
        if IsObject(this.SearchGui)
            try this.SearchGui.Hide()
        if clearQuery && this.SearchQuery != "" {
            this.SearchQuery := ""
            if IsObject(this.SearchEdit)
                this.SearchEdit.Value := ""
            this.Apps := this.AllApps
            this.VisibleStart := 1
            this.SelectedAppIndex := 1
            this.SelectedWindowIndex := 1
            this.RefreshMainGui()
            if this.Apps.Length > 0 {
                this.ShowPreviews(true)
                this.UpdateFocusVisuals()
            }
        }
        this.FocusCheckReadyAt := A_TickCount + 200
        try WinActivate "ahk_id " this.Window.Hwnd
    }

    Commit(*) {
        this.FlushPendingSearchFilter()
        if this.Closed || this.Apps.Length = 0
            return
        this.SelectedAppIndex := Min(Max(1, this.SelectedAppIndex), this.Apps.Length)
        app := this.Apps[this.SelectedAppIndex]
        index := this.PreviewOpen ? this.SelectedWindowIndex : 1
        if app.Windows.Length = 0
            return
        index := Min(Max(1, index), app.Windows.Length)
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

    CloseSelectedWindow() {
        this.FlushPendingSearchFilter()
        if this.Closed || this.Apps.Length = 0
            return

        appIndex := Min(Max(1, this.SelectedAppIndex), this.Apps.Length)
        app := this.Apps[appIndex]
        if app.Windows.Length = 0
            return

        ; 与 Commit 使用同一套解析方式，确保关闭的正是松开 Alt 后会激活的窗口。
        windowIndex := this.PreviewOpen ? this.SelectedWindowIndex : 1
        windowIndex := Min(Max(windowIndex, 1), app.Windows.Length)
        window := app.Windows[windowIndex]
        if this.PendingCloses.Has(window.Hwnd)
            && A_TickCount - this.PendingCloses[window.Hwnd] < 1000
            return
        ; WinClose 不可靠地报告 PostMessage 失败，直接检查 WM_CLOSE 的发送结果。
        if !DllCall("user32\PostMessageW", "Ptr", window.Hwnd, "UInt", 0x10, "Ptr", 0, "Ptr", 0, "Int") {
            errorCode := A_LastError
            message := errorCode = 5
                ? "系统拒绝关闭请求。请以管理员权限运行脚本后重试。"
                : "关闭请求失败。窗口可能已关闭，或应用无法响应。"
            TrayTip message, "全局应用切换器", 2
            return
        }
        ; 不把关闭请求当作成功；保存确认或拒绝关闭时保留原卡片。
        this.PendingCloses[window.Hwnd] := A_TickCount
        this.WatchPendingCloses()
        if this.PendingCloses.Count
            SetTimer this.CloseWatcher, 50
    }

    WatchPendingCloses() {
        previousCritical := A_IsCritical
        Critical
        try {
            if this.Closed {
                SetTimer this.CloseWatcher, 0
                return
            }
            changed := false
            if this.AllApps.Length = 0 {
                this.Close()
                return
            }
            selectedApp := 0
            selectedHwnd := 0
            if this.Apps.Length > 0 {
                this.SelectedAppIndex := Min(Max(1, this.SelectedAppIndex), this.Apps.Length)
                selectedApp := this.Apps[this.SelectedAppIndex]
                this.SelectedWindowIndex := Min(Max(1, this.SelectedWindowIndex), Max(1, selectedApp.Windows.Length))
                selectedHwnd := selectedApp.Windows.Length ? selectedApp.Windows[this.SelectedWindowIndex].Hwnd : 0
            }
            completed := []
            for hwnd in this.PendingCloses {
                if !DllCall("user32\IsWindow", "Ptr", hwnd, "Int") {
                    for app in this.AllApps {
                        index := app.Windows.Length
                        while index >= 1 {
                            if app.Windows[index].Hwnd = hwnd {
                                app.Windows.RemoveAt(index)
                                changed := true
                            }
                            index -= 1
                        }
                    }
                    if this.Apps != this.AllApps {
                        for app in this.Apps {
                            index := app.Windows.Length
                            while index >= 1 {
                                if app.Windows[index].Hwnd = hwnd {
                                    app.Windows.RemoveAt(index)
                                    changed := true
                                }
                                index -= 1
                            }
                        }
                    }
                    completed.Push(hwnd)
                }
            }
            for hwnd in completed
                this.PendingCloses.Delete(hwnd)
            if !this.PendingCloses.Count
                SetTimer this.CloseWatcher, 0
            if !changed
                return
            index := this.AllApps.Length
            while index >= 1 {
                if this.AllApps[index].Windows.Length = 0
                    this.AllApps.RemoveAt(index)
                index -= 1
            }
            if this.Apps != this.AllApps {
                index := this.Apps.Length
                while index >= 1 {
                    if this.Apps[index].Windows.Length = 0
                        this.Apps.RemoveAt(index)
                    index -= 1
                }
            }
            if this.AllApps.Length = 0 {
                this.Close()
                return
            }
            if this.Apps.Length = 0 {
                if this.SearchMode {
                    this.VisibleStart := 1
                    this.SelectedAppIndex := 1
                    this.SelectedWindowIndex := 1
                    this.RefreshMainGui()
                    this.HidePreviews()
                    this.UpdateSelection()
                    this.UpdateSearchCountLabel()
                    return
                }
                this.Close()
                return
            }
            oldWindowIndex := this.SelectedWindowIndex
            this.SelectedAppIndex := Min(this.SelectedAppIndex, this.Apps.Length)
            for index, app in this.Apps {
                if app = selectedApp {
                    this.SelectedAppIndex := index
                    break
                }
            }
            app := this.Apps[this.SelectedAppIndex]
            this.SelectedWindowIndex := app = selectedApp ? Min(oldWindowIndex, app.Windows.Length) : 1
            for index, window in app.Windows {
                if window.Hwnd = selectedHwnd {
                    this.SelectedWindowIndex := index
                    break
                }
            }
            this.VisibleStart := Max(1, Min(this.VisibleStart, this.Apps.Length - Min(this.VisibleCount, this.Apps.Length) + 1))
            this.RefreshMainGui()
            this.EnsureSelectedIconVisible()
            this.ShowPreviews(true)
            this.UpdateFocusVisuals()
            if this.SearchMode
                this.UpdateSearchCountLabel()
        } finally {
            Critical previousCritical
        }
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
        this.PreviewSlots := []
    }

    Close(clearGlobal := true) {
        global activeGlobalAppSwitcher
        if this.Closed
            return
        this.Closed := true
        this.ResetOutlineAnimation(this.SelectionAnimation)
        this.ResetOutlineAnimation(this.PreviewAnimation)
        this.SelectionAnimation.Timer := 0
        this.PreviewAnimation.Timer := 0
        if this.FocusWatcher {
            SetTimer this.FocusWatcher, 0
            this.FocusWatcher := 0
        }
        if this.ReleaseWatcher {
            SetTimer this.ReleaseWatcher, 0
            this.ReleaseWatcher := 0
        }
        if this.CloseWatcher {
            SetTimer this.CloseWatcher, 0
            this.CloseWatcher := 0
        }
        if this.SearchDebounceTimer {
            SetTimer this.SearchDebounceTimer, 0
            this.SearchDebounceTimer := 0
        }
        this.PendingCloses.Clear()
        this.ClosePreviews()
        if IsObject(this.SearchGui)
            try this.SearchGui.Destroy()
        if this.SearchIconHandle {
            try DllCall("user32\DestroyIcon", "Ptr", this.SearchIconHandle)
            this.SearchIconHandle := 0
        }
        this.SearchGui := 0
        this.SearchEdit := 0
        this.SearchCountText := 0
        this.EmptySearchLabel := 0
        if IsObject(this.SelectionOutline)
            try this.SelectionOutline.Destroy()
        this.SelectionOutline := 0
        if IsObject(this.Window)
            try this.Window.Destroy()
        this.Window := 0
        this.LeftOverflowControl := 0
        this.RightOverflowControl := 0
        this.IconControls := []
        this.BadgeControls := []
        this.IndexControls := []
        this.AllApps := []
        this.Apps := []
        for hIcon in this.OverflowIcons
            try DllCall("user32\DestroyIcon", "Ptr", hIcon)
        this.OverflowIcons := []
        if clearGlobal && IsObject(activeGlobalAppSwitcher)
            && activeGlobalAppSwitcher = this
            activeGlobalAppSwitcher := 0
    }
}

